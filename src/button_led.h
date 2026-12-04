#ifndef BUTTON_LED_H
#define BUTTON_LED_H

#include <Arduino.h>

enum class ButtonAction {
    None,
    ShortPress,
    BlePairing,
    FactoryReset
};

void initHardwareIO();
void setLed(bool on);
void toggleLed();
void blinkLed(int count, int onMs, int offMs);
ButtonAction readButtonAction();

#endif
