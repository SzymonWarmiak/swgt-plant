#ifndef IRRIGATION_H
#define IRRIGATION_H

#include "sensors.h"
#include "supabase_client.h"

bool shouldWaterNow(const DeviceSettings& cfg, const SensorData& data);
bool hasEnoughWater(const SensorData& data);
void executeWatering(int durationSec);

#endif
