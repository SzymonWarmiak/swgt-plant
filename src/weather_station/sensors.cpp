#include "sensors.h"
#include "pins.h"
#include <Wire.h>
#include <Adafruit_BMP280.h>
#include <DHT.h>

#define DHTTYPE DHT11

static Adafruit_BMP280 bmp;
static DHT dht(PIN_DHT, DHTTYPE);
static bool bmpReady = false;
RTC_DATA_ATTR static float lastValidHumidity = 50.0f;

#if ENABLE_SOIL_SENSORS
static int readSoilRaw(int pin) {
    long sum = 0;
    for (int i = 0; i < 8; i++) {
        sum += analogRead(pin);
        delay(10);
    }
    return (int)(sum / 8);
}

static float rawToSoilPercent(int raw) {
    float percent = 100.0f * (float)(SOIL_ADC_DRY - raw) / (float)(SOIL_ADC_DRY - SOIL_ADC_WET);
    if (percent < 0.0f) return 0.0f;
    if (percent > 100.0f) return 100.0f;
    return percent;
}
#endif

bool initSensors() {
    Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
    dht.begin();

#if ENABLE_SOIL_SENSORS
    analogReadResolution(12);
    pinMode(PIN_SOIL_1, INPUT);
    pinMode(PIN_SOIL_2, INPUT);
#endif

#if ENABLE_WATER_LEVEL_SENSOR
    pinMode(PIN_WATER_LEVEL, INPUT_PULLUP);
#endif

    bmpReady = bmp.begin(0x76) || bmp.begin(0x77);
    if (!bmpReady) {
        return false;
    }

    bmp.setSampling(Adafruit_BMP280::MODE_NORMAL,
                    Adafruit_BMP280::SAMPLING_X2,
                    Adafruit_BMP280::SAMPLING_X16,
                    Adafruit_BMP280::FILTER_X16,
                    Adafruit_BMP280::STANDBY_MS_500);
    return true;
}

SensorData readAllSensors() {
    SensorData data;
    data.bmpOk = bmpReady;
    data.temperature = NAN;
    data.pressure = NAN;
    data.humidity = NAN;
    data.dhtFresh = false;
    data.hasSoil1 = false;
    data.soilMoisture1 = 0.0f;
    data.soilRaw1 = 0;
    data.hasSoil2 = false;
    data.soilMoisture2 = 0.0f;
    data.soilRaw2 = 0;
    data.hasWaterLevel = false;
    data.waterLevelOk = true;
    data.isValid = false;

    if (bmpReady) {
        data.temperature = bmp.readTemperature();
        data.pressure = bmp.readPressure() / 100.0f;
    }

    for (int attempt = 0; attempt < 3; attempt++) {
        float h = dht.readHumidity();
        if (!isnan(h) && h >= 0.0f && h <= 100.0f) {
            data.humidity = h;
            data.dhtFresh = true;
            lastValidHumidity = h;
            break;
        }
        if (attempt < 2) {
            delay(1200);
        }
    }

    if (!data.dhtFresh) {
        data.humidity = lastValidHumidity;
    }

#if ENABLE_SOIL_SENSORS
    data.hasSoil1 = true;
    data.soilRaw1 = readSoilRaw(PIN_SOIL_1);
    data.soilMoisture1 = rawToSoilPercent(data.soilRaw1);
    data.hasSoil2 = true;
    data.soilRaw2 = readSoilRaw(PIN_SOIL_2);
    data.soilMoisture2 = rawToSoilPercent(data.soilRaw2);
#endif

#if ENABLE_WATER_LEVEL_SENSOR
    data.hasWaterLevel = true;
    data.waterLevelOk = (digitalRead(PIN_WATER_LEVEL) == WATER_LEVEL_OK_STATE);
#endif

    bool tempOk = !isnan(data.temperature) && data.temperature > -40.0f && data.temperature < 85.0f;
    bool presOk = !isnan(data.pressure) && data.pressure > 300.0f && data.pressure < 1200.0f;

    data.isValid = bmpReady && tempOk && presOk;
    return data;
}
