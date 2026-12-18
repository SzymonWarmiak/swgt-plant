#include "button_led.h"
#include "pins.h"

void initHardwareIO() {
    pinMode(PIN_PUMP, OUTPUT);
    digitalWrite(PIN_PUMP, LOW);
    pinMode(PIN_BUTTON, INPUT_PULLUP);
    pinMode(PIN_BUTTON_WATER, INPUT_PULLUP);
    pinMode(PIN_LED_STATUS, OUTPUT);
    digitalWrite(PIN_LED_STATUS, LOW);
}

void setLed(bool on) {
    digitalWrite(PIN_LED_STATUS, on ? HIGH : LOW);
}

void toggleLed() {
    digitalWrite(PIN_LED_STATUS, !digitalRead(PIN_LED_STATUS));
}

void blinkLed(int count, int onMs, int offMs) {
    for (int i = 0; i < count; i++) {
        setLed(true);
        delay(onMs);
        setLed(false);
        delay(offMs);
    }
}

ButtonAction readButtonAction() {
    if (digitalRead(PIN_BUTTON) == LOW) {
        unsigned long startMs = millis();
        unsigned long lastToggleMs = startMs;
        bool enteredBleWindow = false;

        while (digitalRead(PIN_BUTTON) == LOW) {
            unsigned long elapsed = millis() - startMs;

            if (elapsed >= HOLD_FACTORY_RESET_MS) {
                blinkLed(5, 80, 80);
                return ButtonAction::FactoryReset;
            }

            if (elapsed >= HOLD_BLE_MS) {
                enteredBleWindow = true;
                if (millis() - lastToggleMs >= 300) {
                    toggleLed();
                    lastToggleMs = millis();
                }
            }

            delay(25);
        }

        setLed(false);
        if (enteredBleWindow) {
            return ButtonAction::BlePairing;
        }
        return ButtonAction::ShortPress;
    }

    if (digitalRead(PIN_BUTTON_WATER) == LOW) {
        unsigned long startMs = millis();
        bool enteredWaterWindow = false;

        while (digitalRead(PIN_BUTTON_WATER) == LOW) {
            if (millis() - startMs >= HOLD_MANUAL_WATER_MS) {
                enteredWaterWindow = true;
                setLed(true);
            }
            delay(25);
        }

        setLed(false);
        if (enteredWaterWindow) {
            blinkLed(2, 120, 100);
            return ButtonAction::ManualWater;
        }
        return ButtonAction::ShortPress;
    }

    return ButtonAction::None;
}
