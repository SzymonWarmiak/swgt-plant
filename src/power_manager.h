#ifndef POWER_MANAGER_H
#define POWER_MANAGER_H

#include <Arduino.h>
#include <esp_sleep.h>

esp_sleep_wakeup_cause_t getWakeupCause();
const char* getWakeupLabel(esp_sleep_wakeup_cause_t cause);
void enterDeepSleep(uint64_t sleepSeconds);

#endif
