#include <Arduino.h>
#include "pins.h"
#include "button_led.h"
#include "sensors.h"
#include "wifi_manager_swgt.h"
#include "ble_provisioning.h"
#include "supabase_client.h"
#include "irrigation.h"
#include "power_manager.h"

enum class AppState {
    Init,
    CheckButton,
    FactoryReset,
    BlePairing,
    ConnectWiFi,
    ReadSensors,
    SyncCloud,
    Watering,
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

    while (state != AppState::Done) {
        switch (state) {
            case AppState::Init: {
                initHardwareIO();
                delay(1000);
                Serial.begin(115200);
                bootCount++;
                deviceId = getDeviceId();
                esp_sleep_wakeup_cause_t wakeup = getWakeupCause();
                Serial.printf("\n\n=== CYKL NR: %d | DEVICE ID: %s ===\n", bootCount, deviceId.c_str());
                Serial.printf("POBUDKA: %s\n", getWakeupLabel(wakeup));
                state = AppState::CheckButton;
                break;
            }

            case AppState::CheckButton: {
                ButtonAction action = readButtonAction();
                if (action == ButtonAction::FactoryReset) {
                    state = AppState::FactoryReset;
                } else if (action == ButtonAction::ManualWater) {
                    manualWaterRequested = true;
                    state = hasSavedWiFi() ? AppState::ConnectWiFi : AppState::ReadSensors;
                } else if (action == ButtonAction::BlePairing || !hasSavedWiFi()) {
                    state = AppState::BlePairing;
                } else {
                    state = AppState::ConnectWiFi;
                }
                break;
            }

            case AppState::FactoryReset: {
                Serial.println("FACTORY RESET: Czyszczenie ustawień Wi-Fi...");
                clearWiFi();
                bootCount = 0;
                state = AppState::BlePairing;
                break;
            }

            case AppState::BlePairing: {
                bool paired = runBleProvisioning(deviceId, BLE_MAX_ATTEMPTS, BLE_TIMEOUT_MS);
                wifiOnline = paired;
                state = paired ? AppState::ReadSensors : AppState::DeepSleep;
                break;
            }

            case AppState::ConnectWiFi: {
                wifiOnline = reconnectSavedWiFiWithRetries(WIFI_RECONNECT_RETRIES);
                if (wifiOnline) {
                    state = AppState::ReadSensors;
                } else if (manualWaterRequested) {
                    state = AppState::ReadSensors;
                } else {
                    state = AppState::DeepSleep;
                }
                break;
            }

            case AppState::ReadSensors: {
                if (!initSensors()) {
                    Serial.println("Sensory: BŁĄD inicjalizacji BMP280/DHT11");
                } else {
                    Serial.println("Sensory: OK");
                }
                delay(1000);
                sensorData = readAllSensors();
                if (sensorData.isValid) {
                    Serial.printf("Odczyt: %.2f C, %.2f hPa, %.1f %% (%s) | Gleba: %.0f%% / %.0f%% | Woda: %s\n",
                                  sensorData.temperature,
                                  sensorData.pressure,
                                  sensorData.humidity,
                                  sensorData.dhtFresh ? "DHT OK" : "DHT fallback",
                                  sensorData.soilMoisture1,
                                  sensorData.soilMoisture2,
                                  sensorData.waterLevelOk ? "OK" : "BRAK");
                } else {
                    Serial.println("Odczyt: Nieprawidłowe dane (BMP280 NaN)");
                }
                state = wifiOnline ? AppState::SyncCloud
                                   : (manualWaterRequested ? AppState::Watering : AppState::DeepSleep);
                break;
            }

            case AppState::SyncCloud: {
                deviceCfg = fetchOrRegisterDevice(deviceId);
                if (sensorData.isValid) {
                    if (uploadMeasurement(deviceId, sensorData)) {
                        Serial.println("Supabase: Pomiar zapisany.");
                        blinkLed(1, 400, 100);
                    }
                }
                state = (manualWaterRequested || shouldWaterNow(deviceCfg, sensorData))
                            ? AppState::Watering
                            : AppState::DeepSleep;
                break;
            }

            case AppState::Watering: {
                if (hasEnoughWater(sensorData)) {
                    int durationSec = deviceCfg.valid ? deviceCfg.waterDurationSec : 5;
                    if (wifiOnline && deviceCfg.valid) {
                        if (reportWateringDone(deviceId, deviceCfg)) {
                            Serial.println("Supabase: Zaktualizowano stan podlewania.");
                        }
                    }
                    disconnectWiFi();
                    wifiOnline = false;
                    executeWatering(durationSec);
                } else {
                    Serial.println("Podlewanie: Brak wody w zbiorniku.");
                }
                state = AppState::DeepSleep;
                break;
            }

            case AppState::DeepSleep: {
                disconnectWiFi();
                enterDeepSleep(SLEEP_TIME_SEC);
                state = AppState::Done;
                break;
            }

            case AppState::Done:
                break;
        }
    }
}

void loop() {}
