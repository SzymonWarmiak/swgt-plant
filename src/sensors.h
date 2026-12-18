#ifndef SENSORS_H
#define SENSORS_H

#include <Arduino.h>

struct SensorData {
    float temperature;
    float pressure;
    float humidity;
    bool dhtFresh;
    bool hasSoil1;
    float soilMoisture1;
    bool hasSoil2;
    float soilMoisture2;
    bool hasWaterLevel;
    bool waterLevelOk;
    bool isValid;
};

bool initSensors();
SensorData readAllSensors();

#endif
