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
                state = paired ? AppState::ReadSensors : AppState::DeepSleep;
                break;
            }

            case AppState::ConnectWiFi: {
                bool connected = reconnectSavedWiFiWithRetries(WIFI_RECONNECT_RETRIES);
                state = connected ? AppState::ReadSensors : AppState::DeepSleep;
                break;
            }

            case AppState::ReadSensors: {
                if (!initSensors()) {
                    Serial.println("Sensory: BŁĄD inicjalizacji BMP280/DHT11");
                } else {
                    Serial.println("Sensory: OK");
                }
                delay(500);
                sensorData = readAllSensors();
                if (sensorData.isValid) {
                    Serial.printf("Odczyt: %.2f C, %.2f hPa, %.2f %%\n",
                                  sensorData.temperature,
                                  sensorData.pressure,
                                  sensorData.humidity);
                } else {
                    Serial.println("Odczyt: Nieprawidłowe dane (NaN)");
                }
                state = AppState::SyncCloud;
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
                state = shouldWaterNow(deviceCfg, sensorData)
                            ? AppState::Watering
                            : AppState::DeepSleep;
                break;
            }

            case AppState::Watering: {
                if (hasEnoughWater(sensorData)) {
                    executeWatering(deviceCfg.waterDurationSec);
                    if (reportWateringDone(deviceId, deviceCfg)) {
                        Serial.println("Supabase: Zaktualizowano stan podlewania.");
                    }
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
