#include "button_led.h"
#include "pins.h"

void initHardwareIO() {
    pinMode(PIN_PUMP, OUTPUT);
    digitalWrite(PIN_PUMP, LOW);
    pinMode(PIN_BUTTON, INPUT_PULLUP);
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
    if (digitalRead(PIN_BUTTON) != LOW) {
        return ButtonAction::None;
    }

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
