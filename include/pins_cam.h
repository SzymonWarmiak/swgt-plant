#ifndef PINS_CAM_H
#define PINS_CAM_H

#include <stdint.h>

#define SWGT_DEVICE_TYPE             "intercom_cam"

#define PIN_FLASH_LED                4
#define PIN_RING                     13
#define PIN_BUTTON                   14
#define PIN_LED_STATUS               33
#define LED_ACTIVE_LOW               1

#define CAM_PIN_PWDN                 32
#define CAM_PIN_RESET                -1
#define CAM_PIN_XCLK                 0
#define CAM_PIN_SIOD                 26
#define CAM_PIN_SIOC                 27
#define CAM_PIN_D7                   35
#define CAM_PIN_D6                   34
#define CAM_PIN_D5                   39
#define CAM_PIN_D4                   36
#define CAM_PIN_D3                   21
#define CAM_PIN_D2                   19
#define CAM_PIN_D1                   18
#define CAM_PIN_D0                   5
#define CAM_PIN_VSYNC                25
#define CAM_PIN_HREF                 23
#define CAM_PIN_PCLK                 22

#define INTERCOM_DEFAULT_WINDOW_SEC  120
#define INTERCOM_MIN_WINDOW_SEC      30
#define INTERCOM_MAX_WINDOW_SEC      900

#define SLEEP_DEFAULT_MINUTES        30
#define SLEEP_MIN_MINUTES            1
#define SLEEP_MAX_MINUTES            1440

#define HOLD_BLE_MS                  3000UL
#define HOLD_FACTORY_RESET_MS        10000UL

#define WIFI_TX_POWER_LEVEL          WIFI_POWER_15dBm
#define WIFI_RECONNECT_RETRIES       3
#define WIFI_CONNECT_TIMEOUT_MS      12000UL
#define WIFI_RETRY_DELAY_MS          2000UL

#define BLE_MAX_ATTEMPTS             5
#define BLE_TIMEOUT_MS               180000UL

#endif
