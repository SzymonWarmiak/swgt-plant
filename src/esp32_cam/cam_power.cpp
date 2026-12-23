#include "cam_power.h"
#include "pins.h"
#include "button_led.h"
#include "cam_driver.h"
#include "cam_stream_server.h"
#include <driver/rtc_io.h>

esp_sleep_wakeup_cause_t getCamWakeupCause() {
    return esp_sleep_get_wakeup_cause();
}

const char* getCamWakeupLabel(esp_sleep_wakeup_cause_t cause) {
    if (cause == ESP_SLEEP_WAKEUP_EXT0) {
        return "Dzwonek (GPIO13)";
    }
    if (cause == ESP_SLEEP_WAKEUP_EXT1) {
        return "Przycisk EXT1";
    }
    if (cause == ESP_SLEEP_WAKEUP_TIMER) {
        return "Timer";
    }
    return "Start systemu";
}

void enterCamDeepSleep() {
    stopCamStreamServer();
    deinitCamera();

    pinMode(CAM_PIN_PWDN, OUTPUT);
    digitalWrite(CAM_PIN_PWDN, HIGH);
    rtc_gpio_hold_en((gpio_num_t)CAM_PIN_PWDN);

    setLed(false);
    rtc_gpio_hold_en((gpio_num_t)PIN_LED_STATUS);

    pinMode(PIN_FLASH_LED, OUTPUT);
    digitalWrite(PIN_FLASH_LED, LOW);
    rtc_gpio_hold_en((gpio_num_t)PIN_FLASH_LED);

    rtc_gpio_pullup_en((gpio_num_t)PIN_RING);
    rtc_gpio_pulldown_dis((gpio_num_t)PIN_RING);
    esp_sleep_enable_ext0_wakeup((gpio_num_t)PIN_RING, 0);

    Serial.println("ESP32-CAM: Zasypiam (kamera OFF, wybudzenie z dzwonka GPIO13)...");
    Serial.flush();
    esp_deep_sleep_start();
}
