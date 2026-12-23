#include <Arduino.h>
#include "pins.h"
#include "button_led.h"
#include "wifi_manager_swgt.h"
#include "ble_provisioning.h"
#include "debug_telemetry.h"
#include "cam_driver.h"
#include "cam_stream_server.h"
#include "cam_supabase.h"
#include "cam_power.h"
#include <WiFi.h>

enum class CamState {
    Init,
    CheckButton,
    FactoryReset,
    BlePairing,
    InitCamera,
    ConnectWiFi,
    RingCapture,
    ActiveWindow,
    DebugIdle,
    DeepSleep,
    Done
};

RTC_DATA_ATTR int camBootCount = 0;

static String captureAndUpload(const String& deviceId, const String& fileName, int& outBytes) {
    outBytes = 0;
    camera_fb_t* fb = acquireCameraFrame(1500);
    if (fb == nullptr) {
        return "";
    }
    outBytes = (int)fb->len;
    String url = uploadCameraJpeg(deviceId, fileName, fb->buf, fb->len);
    releaseCameraFrame(fb);
    return url;
}

void setup() {
    CamState state = CamState::Init;
    String deviceId;
    String deviceName;
    String localIp;
    String lastSnapshotUrl;
    bool isRingWake = false;
    bool wifiOnline = false;
    int awakeWindowSec = INTERCOM_DEFAULT_WINDOW_SEC;
    int64_t serverNowUtc = 0;
    int64_t awakeUntilUtc = 0;
    unsigned long activeStartMs = 0;

    while (state != CamState::Done) {
        dbgPollCommand();

        switch (state) {
            case CamState::Init: {
                initHardwareIO();
                Serial.begin(115200);
                unsigned long t0 = millis();
                while (millis() - t0 < 800) {
                    dbgPollCommand();
                    delay(50);
                }
                camBootCount++;
                deviceId = getDeviceId();
                dbgInit(deviceId, camBootCount);
                esp_sleep_wakeup_cause_t wake = getCamWakeupCause();
                isRingWake = (wake == ESP_SLEEP_WAKEUP_EXT0) || (digitalRead(PIN_RING) == LOW);
                const char* wakeLabel = getCamWakeupLabel(wake);
                Serial.printf("\n\n=== SWGT INTERCOM #%d | DEVICE ID: %s ===\n", camBootCount, deviceId.c_str());
                Serial.printf("POBUDKA: %s\n", wakeLabel);
                dbgEmitWakeup(wakeLabel);
                dbgEmitState("Init", wakeLabel);
                state = CamState::CheckButton;
                break;
            }

            case CamState::CheckButton: {
                dbgEmitState("CheckButton", "Sprawdzanie PAIR/RST i Dzwonka");
                ButtonAction action = readButtonAction();
                if (action == ButtonAction::FactoryReset) {
                    dbgEmitButtons(true, false, "FactoryReset");
                    state = CamState::FactoryReset;
                } else if (action == ButtonAction::BlePairing || !hasSavedWiFi()) {
                    dbgEmitButtons(action == ButtonAction::BlePairing, false,
                                   action == ButtonAction::BlePairing ? "BlePairing" : "NoSavedWiFi");
                    state = CamState::BlePairing;
                } else {
                    dbgEmitButtons(false, isRingWake, isRingWake ? "Ring" : "Boot");
                    state = CamState::InitCamera;
                }
                break;
            }

            case CamState::FactoryReset: {
                dbgEmitState("FactoryReset", "Czyszczenie Wi-Fi NVS");
                clearWiFi();
                camBootCount = 0;
                state = CamState::BlePairing;
                break;
            }

            case CamState::BlePairing: {
                dbgEmitState("BlePairing", deviceId.c_str());
                bool paired = runBleProvisioning(deviceId, BLE_MAX_ATTEMPTS, BLE_TIMEOUT_MS);
                if (paired) {
                    Serial.println("BLE: Parowanie OK - restart dla zwolnienia RAM przed startem kamery.");
                    delay(300);
                    ESP.restart();
                }
                state = dbgIsNoSleep() ? CamState::DebugIdle : CamState::DeepSleep;
                break;
            }

            case CamState::InitCamera: {
                dbgEmitState("InitCamera", "Inicjalizacja OV2640");
                if (!initCamera()) {
                    dbgEmitCam(false, 0, "init_failed", "", "", 0);
                }
                state = CamState::ConnectWiFi;
                break;
            }

            case CamState::ConnectWiFi: {
                dbgEmitState("ConnectWiFi", "Łączenie z Wi-Fi");
                wifiOnline = reconnectSavedWiFiWithRetries(WIFI_RECONNECT_RETRIES);
                if (wifiOnline) {
                    localIp = WiFi.localIP().toString();
                    state = CamState::RingCapture;
                } else {
                    state = dbgIsNoSleep() ? CamState::DebugIdle : CamState::DeepSleep;
                }
                break;
            }

            case CamState::RingCapture: {
                dbgEmitState("RingCapture", "Zdjęcie + upload + push");
                ensureIntercomRegistered(deviceId, deviceName);
                IntercomStateData prevState = fetchIntercomState(deviceId);
                serverNowUtc = prevState.serverNowUtc;
                if (prevState.valid) {
                    awakeWindowSec = prevState.awakeWindowSec;
                    setFlashLed(prevState.flashEnabled);
                }

                int bytes = 0;
                String fileName = "ring_" + String(serverNowUtc > 0 ? (long)serverNowUtc : (long)millis()) + ".jpg";
                if (isCameraReady()) {
                    lastSnapshotUrl = captureAndUpload(deviceId, fileName, bytes);
                }

                const char* evType = isRingWake ? "ring" : "boot_capture";
                insertIntercomEvent(deviceId, evType, lastSnapshotUrl);
                upsertIntercomStateAwake(
                    deviceId,
                    localIp,
                    lastSnapshotUrl,
                    awakeWindowSec,
                    isRingWake,
                    serverNowUtc,
                    awakeUntilUtc
                );

                if (isRingWake) {
                    triggerIntercomPush(deviceId, deviceName, "ring", lastSnapshotUrl);
                }

                dbgEmitCam(lastSnapshotUrl.length() > 0, bytes, evType, lastSnapshotUrl, localIp, awakeWindowSec);
                startCamStreamServer();
                activeStartMs = millis();
                state = CamState::ActiveWindow;
                break;
            }

            case CamState::ActiveWindow: {
                dbgEmitState("ActiveWindow", ("Podgląd " + String(awakeWindowSec) + " s (" + localIp + ")").c_str());
                unsigned long windowDurationMs = (unsigned long)awakeWindowSec * 1000UL;
                unsigned long lastPollMs = 0;
                unsigned long lastLiveUploadMs = 0;
                bool keepAwake = false;
                bool liveCloud = false;

                while (state == CamState::ActiveWindow) {
                    DebugCommand cmd = dbgPollCommand();
                    if (cmd == DebugCommand::ForceSleep || cmd == DebugCommand::StopAction) {
                        break;
                    }
                    if (cmd == DebugCommand::FactoryReset) {
                        state = CamState::FactoryReset;
                        break;
                    }
                    if (cmd == DebugCommand::StartBle) {
                        stopCamStreamServer();
                        deinitCamera();
                        state = CamState::BlePairing;
                        break;
                    }

                    unsigned long nowMs = millis();

                    if (nowMs - lastPollMs >= 2500) {
                        lastPollMs = nowMs;
                        IntercomStateData st = fetchIntercomState(deviceId);
                        if (st.valid) {
                            keepAwake = st.keepAwake;
                            liveCloud = st.liveCloudEnabled;
                            setFlashLed(st.flashEnabled);

                            if (st.sleepNowPending) {
                                Serial.println("Intercom: Żądanie uśpienia z aplikacji.");
                                break;
                            }

                            if (st.awakeUntilUtc > 0 && st.serverNowUtc > 0) {
                                int64_t diffSec = st.awakeUntilUtc - st.serverNowUtc;
                                if (diffSec > 0) {
                                    activeStartMs = nowMs;
                                    windowDurationMs = (unsigned long)diffSec * 1000UL;
                                } else if (!keepAwake) {
                                    break;
                                }
                            }

                            if (st.captureNowPending && isCameraReady()) {
                                int capBytes = 0;
                                String capName = "manual_" + String(st.serverNowUtc > 0 ? (long)st.serverNowUtc : (long)nowMs) + ".jpg";
                                String capUrl = captureAndUpload(deviceId, capName, capBytes);
                                if (capUrl.length() > 0) {
                                    lastSnapshotUrl = capUrl;
                                    insertIntercomEvent(deviceId, "manual_capture", capUrl);
                                    patchIntercomStateRaw(
                                        deviceId,
                                        "{\"capture_now_pending\":false,\"last_snapshot_url\":\"" + capUrl + "\"}"
                                    );
                                    dbgEmitCam(true, capBytes, "manual_capture", capUrl, localIp, (int)(windowDurationMs / 1000UL));
                                } else {
                                    patchIntercomStateRaw(deviceId, "{\"capture_now_pending\":false}");
                                }
                            }
                        }

                        int remSec = 0;
                        if (keepAwake) {
                            remSec = 999;
                        } else if (nowMs - activeStartMs < windowDurationMs) {
                            remSec = (int)((windowDurationMs - (nowMs - activeStartMs)) / 1000UL);
                        }
                        dbgEmitCam(isCameraReady(), 0, keepAwake ? "keep_awake" : "active", lastSnapshotUrl, localIp, remSec);
                    }

                    if (liveCloud && isCameraReady() && (nowMs - lastLiveUploadMs >= 2500)) {
                        lastLiveUploadMs = nowMs;
                        int liveBytes = 0;
                        captureAndUpload(deviceId, "live.jpg", liveBytes);
                    }

                    if (!keepAwake && !dbgIsNoSleep() && (nowMs - activeStartMs >= windowDurationMs)) {
                        Serial.println("Intercom: Koniec okna aktywności.");
                        break;
                    }

                    delay(50);
                }

                if (state == CamState::ActiveWindow) {
                    setFlashLed(false);
                    stopCamStreamServer();
                    setIntercomSleeping(deviceId);
                    state = dbgIsNoSleep() ? CamState::DebugIdle : CamState::DeepSleep;
                }
                break;
            }

            case CamState::DebugIdle: {
                dbgEmitState("DebugIdle", "Tryb debug USB (czeka na komendy)");
                while (state == CamState::DebugIdle) {
                    DebugCommand cmd = dbgPollCommand();
                    if (!dbgIsNoSleep() && cmd == DebugCommand::None) {
                        state = CamState::DeepSleep;
                        break;
                    }
                    if (cmd == DebugCommand::ScanWiFi) {
                        dbgEmitWifiScan();
                    } else if (cmd == DebugCommand::RunCycle) {
                        isRingWake = true;
                        state = hasSavedWiFi() ? CamState::InitCamera : CamState::BlePairing;
                    } else if (cmd == DebugCommand::StartBle) {
                        state = CamState::BlePairing;
                    } else if (cmd == DebugCommand::FactoryReset) {
                        state = CamState::FactoryReset;
                    } else if (cmd == DebugCommand::ForceSleep) {
                        dbgSetNoSleep(false);
                        state = CamState::DeepSleep;
                    }
                    delay(30);
                }
                break;
            }

            case CamState::DeepSleep: {
                dbgEmitState("DeepSleep", "Uśpienie (EXT0 dzwonek GPIO13)");
                disconnectWiFi();
                enterCamDeepSleep();
                state = CamState::Done;
                break;
            }

            case CamState::Done:
                break;
        }
    }
}

void loop() {}
