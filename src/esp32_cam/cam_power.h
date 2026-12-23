#ifndef CAM_POWER_H
#define CAM_POWER_H

#include <Arduino.h>
#include <esp_sleep.h>

esp_sleep_wakeup_cause_t getCamWakeupCause();
const char* getCamWakeupLabel(esp_sleep_wakeup_cause_t cause);
void enterCamDeepSleep();

#endif
