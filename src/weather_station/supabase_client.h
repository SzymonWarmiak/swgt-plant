#ifndef SUPABASE_CLIENT_H
#define SUPABASE_CLIENT_H

#include <Arduino.h>
#include <stdint.h>
#include "sensors.h"

struct DeviceSettings {
    bool valid;
    String deviceType;
    int sleepIntervalMin;
    bool autoWaterEnabled;
    int moistureThreshold;
    int waterDurationSec;
    bool waterNowPending;
    int waterIntervalHours;
    int64_t nextScheduledWaterUtc;
    int64_t serverNowUtc;
};

bool uploadMeasurement(const String& deviceId, const SensorData& data);
DeviceSettings fetchOrRegisterDevice(const String& deviceId);
bool reportWateringDone(const String& deviceId, const DeviceSettings& settings);

#endif
