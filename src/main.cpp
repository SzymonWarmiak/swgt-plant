#include <Arduino.h>
#include "pins.h"
#include "button_led.h"
#include "sensors.h"
#include "wifi_manager_swgt.h"
#include "ble_provisioning.h"
#include "supabase_client.h"
#include "irrigation.h"
#include "power_manager.h"
#include "debug_telemetry.h"

enum class AppState {
    Init,
    CheckButton,
    FactoryReset,
    BlePairing,
    ConnectWiFi,
    ReadSensors,
    SyncCloud,
    Watering,
    DebugIdle,
    DeepSleep,
    Done
};

RTC_DATA_ATTR int bootCount = 0;

void setup() {
    AppState state = AppState::Init;
    String deviceId;
    SensorData sensorData;
    DeviceSettings deviceCfg;
    bool manualWaterRequested = false;
    bool wifiOnline = false;
    bool sensorsInitialized = false;
    bool nextStateOnIdle = false;
    int sleepMinutes = loadSleepMinutes();

    while (state != AppState::Done) {
        dbgPollCommand();

        switch (state) {
            case AppState::Init: {
                initHardwareIO();
                Serial.begin(115200);
                unsigned long t0 = millis();
                while (millis() - t0 < 1000) {
                    dbgPollCommand();
                    delay(50);
                }
                bootCount++;
                deviceId = getDeviceId();
                dbgInit(deviceId, bootCount);
                esp_sleep_wakeup_cause_t wakeup = getWakeupCause();
                const char* wakeLabel = getWakeupLabel(wakeup);
                Serial.printf("\n\n=== CYKL NR: %d | DEVICE ID: %s ===\n", bootCount, deviceId.c_str());
                Serial.printf("POBUDKA: %s\n", wakeLabel);
                dbgEmitWakeup(wakeLabel);
                dbgEmitState("Init", wakeLabel);
                state = AppState::CheckButton;
                break;
            }

            case AppState::CheckButton: {
                dbgEmitState("CheckButton", "Sprawdzanie SW1/SW2");
                ButtonAction action = readButtonAction();
                if (action == ButtonAction::FactoryReset) {
                    dbgEmitButtons(true, false, "FactoryReset");
                    state = AppState::FactoryReset;
                } else if (action == ButtonAction::ManualWater) {
                    dbgEmitButtons(false, true, "ManualWater");
                    manualWaterRequested = true;
                    state = hasSavedWiFi() ? AppState::ConnectWiFi : AppState::ReadSensors;
                } else if (action == ButtonAction::BlePairing || !hasSavedWiFi()) {
                    dbgEmitButtons(action == ButtonAction::BlePairing, false,
                                   action == ButtonAction::BlePairing ? "BlePairing" : "NoSavedWiFi");
                    state = AppState::BlePairing;
                } else {
                    dbgEmitButtons(false, false, action == ButtonAction::ShortPress ? "ShortPress" : "Timer");
                    state = AppState::ConnectWiFi;
                }
                break;
            }

            case AppState::FactoryReset: {
                dbgEmitState("FactoryReset", "Czyszczenie Wi-Fi NVS");
                Serial.println("FACTORY RESET: Czyszczenie ustawień Wi-Fi...");
                clearWiFi();
                bootCount = 0;
                state = AppState::BlePairing;
                break;
            }

            case AppState::BlePairing: {
                dbgEmitState("BlePairing", deviceId.c_str());
                bool paired = runBleProvisioning(deviceId, BLE_MAX_ATTEMPTS, BLE_TIMEOUT_MS);
                wifiOnline = paired;
                state = paired ? AppState::ReadSensors : (dbgIsNoSleep() ? AppState::DebugIdle : AppState::DeepSleep);
                break;
            }

            case AppState::ConnectWiFi: {
                dbgEmitState("ConnectWiFi", "Łączenie z zapisaną siecią");
                wifiOnline = reconnectSavedWiFiWithRetries(WIFI_RECONNECT_RETRIES);
                if (wifiOnline) {
                    state = AppState::ReadSensors;
                } else if (manualWaterRequested) {
                    state = AppState::ReadSensors;
                } else {
                    state = dbgIsNoSleep() ? AppState::DebugIdle : AppState::DeepSleep;
                }
                break;
            }

            case AppState::ReadSensors: {
                dbgEmitState("ReadSensors", "Odczyt BMP280, DHT11, Gleba, Woda");
                if (!sensorsInitialized) {
                    sensorsInitialized = initSensors();
                    if (!sensorsInitialized) {
                        Serial.println("Sensory: BŁĄD inicjalizacji BMP280/DHT11");
                    } else {
                        Serial.println("Sensory: OK");
                    }
                    delay(1000);
                }
                sensorData = readAllSensors();
                dbgEmitSensors(sensorData);
                if (sensorData.isValid) {
                    Serial.printf("Odczyt: %.2f C, %.2f hPa, %.1f %% (%s) | Gleba: %.0f%% (%d) / %.0f%% (%d) | Woda: %s\n",
                                  sensorData.temperature,
                                  sensorData.pressure,
                                  sensorData.humidity,
                                  sensorData.dhtFresh ? "DHT OK" : "DHT fallback",
                                  sensorData.soilMoisture1,
                                  sensorData.soilRaw1,
                                  sensorData.soilMoisture2,
                                  sensorData.soilRaw2,
                                  sensorData.waterLevelOk ? "OK" : "BRAK");
                } else {
                    Serial.println("Odczyt: Nieprawidłowe dane (BMP280 NaN)");
                }
                if (nextStateOnIdle) {
                    nextStateOnIdle = false;
                    state = AppState::DebugIdle;
                } else {
                    state = wifiOnline ? AppState::SyncCloud
                                       : (manualWaterRequested ? AppState::Watering
                                                               : (dbgIsNoSleep() ? AppState::DebugIdle : AppState::DeepSleep));
                }
                break;
            }

            case AppState::SyncCloud: {
                dbgEmitState("SyncCloud", "Synchronizacja z chmurą");
                deviceCfg = fetchOrRegisterDevice(deviceId);
                if (deviceCfg.valid) {
                    sleepMinutes = deviceCfg.sleepIntervalMin;
                    saveSleepMinutes(sleepMinutes);
                }
                if (sensorData.isValid) {
                    if (uploadMeasurement(deviceId, sensorData)) {
                        Serial.println("Supabase: Pomiar zapisany.");
                        blinkLed(1, 400, 100);
                    }
                }
                bool waterDue = manualWaterRequested || shouldWaterNow(deviceCfg, sensorData);
                state = waterDue ? AppState::Watering
                                 : (dbgIsNoSleep() ? AppState::DebugIdle : AppState::DeepSleep);
                break;
            }

            case AppState::Watering: {
                const char* reason = manualWaterRequested ? "manual"
                                                          : (deviceCfg.waterNowPending ? "app" : "auto/schedule");
                dbgEmitState("Watering", reason);
                if (hasEnoughWater(sensorData)) {
                    int durationSec = deviceCfg.valid ? deviceCfg.waterDurationSec : 5;
                    if (wifiOnline && deviceCfg.valid) {
                        if (reportWateringDone(deviceId, deviceCfg)) {
                            Serial.println("Supabase: Zaktualizowano stan podlewania.");
                        }
                    }
                    disconnectWiFi();
                    wifiOnline = false;
                    dbgEmitPump(true, durationSec, reason, true);
                    executeWatering(durationSec);
                    dbgEmitPump(false, durationSec, "done", true);
                } else {
                    Serial.println("Podlewanie: Brak wody w zbiorniku.");
                    dbgEmitPump(false, 0, "no_water", false);
                }
                manualWaterRequested = false;
                state = dbgIsNoSleep() ? AppState::DebugIdle : AppState::DeepSleep;
                break;
            }

            case AppState::DebugIdle: {
                dbgEmitState("DebugIdle", "Tryb debug USB (czeka na komendy)");
                bool prevSw1 = (digitalRead(PIN_BUTTON) == LOW);
                bool prevSw2 = (digitalRead(PIN_BUTTON_WATER) == LOW);
                dbgEmitButtons(prevSw1, prevSw2, "idle");

                while (state == AppState::DebugIdle) {
                    DebugCommand cmd = dbgPollCommand();
                    bool curSw1 = (digitalRead(PIN_BUTTON) == LOW);
                    bool curSw2 = (digitalRead(PIN_BUTTON_WATER) == LOW);
                    if (curSw1 != prevSw1 || curSw2 != prevSw2) {
                        prevSw1 = curSw1;
                        prevSw2 = curSw2;
                        dbgEmitButtons(curSw1, curSw2, "live");
                    }

                    if (!dbgIsNoSleep() && cmd == DebugCommand::None) {
                        state = AppState::DeepSleep;
                        break;
                    }

                    if (cmd == DebugCommand::ScanWiFi) {
                        dbgEmitWifiScan();
                    } else if (cmd == DebugCommand::RunCycle) {
                        manualWaterRequested = false;
                        state = hasSavedWiFi() ? AppState::ConnectWiFi : AppState::BlePairing;
                    } else if (cmd == DebugCommand::ReadSensors) {
                        nextStateOnIdle = true;
                        state = AppState::ReadSensors;
                    } else if (cmd == DebugCommand::StartBle) {
                        state = AppState::BlePairing;
                    } else if (cmd == DebugCommand::TriggerWater) {
                        if (!sensorsInitialized) {
                            sensorsInitialized = initSensors();
                        }
                        sensorData = readAllSensors();
                        dbgEmitSensors(sensorData);
                        manualWaterRequested = true;
                        state = AppState::Watering;
                    } else if (cmd == DebugCommand::FactoryReset) {
                        state = AppState::FactoryReset;
                    } else if (cmd == DebugCommand::ForceSleep) {
                        dbgSetNoSleep(false);
                        state = AppState::DeepSleep;
                    }
                    delay(30);
                }
                break;
            }

            case AppState::DeepSleep: {
                unsigned long w0 = millis();
                while (millis() - w0 < 400) {
                    dbgPollCommand();
                    if (dbgIsNoSleep()) break;
                    delay(20);
                }
                if (dbgIsNoSleep()) {
                    state = AppState::DebugIdle;
                    break;
                }
                String sleepMsg = "Usypianie na " + String(sleepMinutes) + " min";
                dbgEmitState("DeepSleep", sleepMsg.c_str());
                disconnectWiFi();
                enterDeepSleep((uint64_t)sleepMinutes * 60ULL);
                state = AppState::Done;
                break;
            }

            case AppState::Done:
                break;
        }
    }
}

void loop() {}
