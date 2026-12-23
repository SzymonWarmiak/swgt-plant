#include "button_led.h"
#include "pins.h"
#ifdef SWGT_DEVICE_CAM
#include <driver/rtc_io.h>
#endif

static bool gLedState = false;

void initHardwareIO() {
#ifdef SWGT_DEVICE_CAM
    rtc_gpio_hold_dis((gpio_num_t)PIN_FLASH_LED);
    rtc_gpio_hold_dis((gpio_num_t)PIN_LED_STATUS);
    rtc_gpio_hold_dis((gpio_num_t)CAM_PIN_PWDN);
    pinMode(PIN_FLASH_LED, OUTPUT);
    digitalWrite(PIN_FLASH_LED, LOW);
    pinMode(PIN_RING, INPUT_PULLUP);
    pinMode(PIN_BUTTON, INPUT_PULLUP);
#else
    pinMode(PIN_PUMP, OUTPUT);
    digitalWrite(PIN_PUMP, LOW);
    pinMode(PIN_BUTTON, INPUT_PULLUP);
    pinMode(PIN_BUTTON_WATER, INPUT_PULLUP);
#endif
    pinMode(PIN_LED_STATUS, OUTPUT);
    setLed(false);
}

void setLed(bool on) {
    gLedState = on;
#if LED_ACTIVE_LOW
    digitalWrite(PIN_LED_STATUS, on ? LOW : HIGH);
#else
    digitalWrite(PIN_LED_STATUS, on ? HIGH : LOW);
#endif
}

void toggleLed() {
    setLed(!gLedState);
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

#ifndef SWGT_DEVICE_CAM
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
#endif

    return ButtonAction::None;
}
