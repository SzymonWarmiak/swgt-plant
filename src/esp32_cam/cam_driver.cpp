#include "cam_driver.h"
#include "pins.h"
#include <driver/rtc_io.h>
#include <freertos/FreeRTOS.h>
#include <freertos/semphr.h>

static bool gCamReady = false;
static bool gFlashOn = false;
static SemaphoreHandle_t gCamMutex = nullptr;

bool initCamera() {
    rtc_gpio_hold_dis((gpio_num_t)PIN_FLASH_LED);
    rtc_gpio_hold_dis((gpio_num_t)CAM_PIN_PWDN);
    pinMode(PIN_FLASH_LED, OUTPUT);
    digitalWrite(PIN_FLASH_LED, LOW);
    gFlashOn = false;

    if (gCamMutex == nullptr) {
        gCamMutex = xSemaphoreCreateMutex();
    }

    if (gCamReady) {
        return true;
    }

    camera_config_t config;
    config.ledc_channel = LEDC_CHANNEL_0;
    config.ledc_timer = LEDC_TIMER_0;
    config.pin_d0 = CAM_PIN_D0;
    config.pin_d1 = CAM_PIN_D1;
    config.pin_d2 = CAM_PIN_D2;
    config.pin_d3 = CAM_PIN_D3;
    config.pin_d4 = CAM_PIN_D4;
    config.pin_d5 = CAM_PIN_D5;
    config.pin_d6 = CAM_PIN_D6;
    config.pin_d7 = CAM_PIN_D7;
    config.pin_xclk = CAM_PIN_XCLK;
    config.pin_pclk = CAM_PIN_PCLK;
    config.pin_vsync = CAM_PIN_VSYNC;
    config.pin_href = CAM_PIN_HREF;
    config.pin_sccb_sda = CAM_PIN_SIOD;
    config.pin_sccb_scl = CAM_PIN_SIOC;
    config.pin_pwdn = CAM_PIN_PWDN;
    config.pin_reset = CAM_PIN_RESET;
    config.xclk_freq_hz = 20000000;
    config.pixel_format = PIXFORMAT_JPEG;

    if (psramFound()) {
        config.frame_size = FRAMESIZE_SVGA;
        config.jpeg_quality = 14;
        config.fb_count = 1;
        config.fb_location = CAMERA_FB_IN_PSRAM;
        config.grab_mode = CAMERA_GRAB_LATEST;
    } else {
        config.frame_size = FRAMESIZE_VGA;
        config.jpeg_quality = 18;
        config.fb_count = 1;
        config.fb_location = CAMERA_FB_IN_DRAM;
        config.grab_mode = CAMERA_GRAB_WHEN_EMPTY;
    }

    esp_err_t err = esp_camera_init(&config);
    if (err != ESP_OK) {
        Serial.printf("Kamera: Błąd inicjalizacji OV2640 (0x%x)\n", err);
        gCamReady = false;
        return false;
    }

    sensor_t* sensor = esp_camera_sensor_get();
    if (sensor != nullptr) {
        sensor->set_brightness(sensor, 0);
        sensor->set_contrast(sensor, 0);
        sensor->set_saturation(sensor, 0);
        sensor->set_whitebal(sensor, 1);
        sensor->set_awb_gain(sensor, 1);
        sensor->set_exposure_ctrl(sensor, 1);
        sensor->set_aec2(sensor, 1);
        sensor->set_gain_ctrl(sensor, 1);
    }

    gCamReady = true;
    for (int i = 0; i < 2; i++) {
        camera_fb_t* warmup = acquireCameraFrame(1000);
        if (warmup != nullptr) {
            releaseCameraFrame(warmup);
        }
        delay(60);
    }

    Serial.printf("Kamera: OV2640 OK (PSRAM: %s)\n", psramFound() ? "TAK" : "NIE");
    return true;
}

void deinitCamera() {
    setFlashLed(false);
    if (gCamReady) {
        if (gCamMutex != nullptr) {
            xSemaphoreTake(gCamMutex, pdMS_TO_TICKS(1500));
        }
        esp_camera_deinit();
        gCamReady = false;
        if (gCamMutex != nullptr) {
            xSemaphoreGive(gCamMutex);
        }
    }
}

bool isCameraReady() {
    return gCamReady;
}

void setFlashLed(bool on) {
    gFlashOn = on;
    digitalWrite(PIN_FLASH_LED, on ? HIGH : LOW);
}

bool isFlashLedOn() {
    return gFlashOn;
}

camera_fb_t* acquireCameraFrame(uint32_t timeoutMs) {
    if (!gCamReady || gCamMutex == nullptr) {
        return nullptr;
    }
    if (xSemaphoreTake(gCamMutex, pdMS_TO_TICKS(timeoutMs)) != pdTRUE) {
        return nullptr;
    }
    camera_fb_t* fb = esp_camera_fb_get();
    if (fb == nullptr) {
        xSemaphoreGive(gCamMutex);
        return nullptr;
    }
    return fb;
}

void releaseCameraFrame(camera_fb_t* fb) {
    if (fb != nullptr) {
        esp_camera_fb_return(fb);
    }
    if (gCamMutex != nullptr) {
        xSemaphoreGive(gCamMutex);
    }
}
