#ifndef PINS_PLANT_H
#define PINS_PLANT_H

#include <stdint.h>

#define SWGT_DEVICE_TYPE           "plant_station"

#define PIN_SOIL_1                 0
#define PIN_SOIL_2                 1
#define PIN_DHT                    2
#define PIN_BUTTON                 3
#define PIN_BUTTON_WATER           4
#define PIN_PUMP                   5
#define PIN_WATER_LEVEL            7
#define PIN_I2C_SDA                8
#define PIN_I2C_SCL                9
#define PIN_LED_STATUS             10
#define LED_ACTIVE_LOW             0

#define ENABLE_SOIL_SENSORS        1
#define ENABLE_WATER_LEVEL_SENSOR  1
#define WATER_LEVEL_OK_STATE       HIGH

#define SOIL_ADC_DRY               3200
#define SOIL_ADC_WET               1300

#define SLEEP_DEFAULT_MINUTES      30
#define SLEEP_MIN_MINUTES          1
#define SLEEP_MAX_MINUTES          1440
#define SLEEP_TIME_SEC             1800ULL

#define HOLD_MANUAL_WATER_MS       1500UL
#define HOLD_BLE_MS                3000UL
#define HOLD_FACTORY_RESET_MS      10000UL

#define WIFI_TX_POWER_LEVEL        WIFI_POWER_8_5dBm
#define WIFI_RECONNECT_RETRIES     3
#define WIFI_CONNECT_TIMEOUT_MS    12000UL
#define WIFI_RETRY_DELAY_MS        2000UL

#define BLE_MAX_ATTEMPTS           5
#define BLE_TIMEOUT_MS             180000UL

#define PUMP_MIN_SEC               1
#define PUMP_MAX_SEC               15

#endif
