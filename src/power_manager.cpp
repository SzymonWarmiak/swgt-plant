#include "power_manager.h"
#include "pins.h"
#include "button_led.h"

#define US_TO_S_FACTOR 1000000ULL

esp_sleep_wakeup_cause_t getWakeupCause() {
    return esp_sleep_get_wakeup_cause();
}

const char* getWakeupLabel(esp_sleep_wakeup_cause_t cause) {
    if (cause == ESP_SLEEP_WAKEUP_GPIO) {
        return "Wymuszona przyciskiem";
    }
    if (cause == ESP_SLEEP_WAKEUP_TIMER) {
        return "Czas na pomiar";
    }
    return "Start systemu";
}

void enterDeepSleep(uint64_t sleepSeconds) {
    digitalWrite(PIN_PUMP, LOW);
    setLed(false);
    Serial.println("Zasypiam...");
    Serial.flush();

    esp_sleep_enable_timer_wakeup(sleepSeconds * US_TO_S_FACTOR);
    esp_deep_sleep_enable_gpio_wakeup(
        (1ULL << PIN_BUTTON) | (1ULL << PIN_BUTTON_WATER),
        ESP_GPIO_WAKEUP_GPIO_LOW
    );
    esp_deep_sleep_start();
}
