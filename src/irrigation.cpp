#include "irrigation.h"
#include "pins.h"
#include "button_led.h"
#include <Arduino.h>

static bool isAutoWaterDue(const DeviceSettings& cfg, const SensorData& data) {
    if (!cfg.autoWaterEnabled) return false;
    if (!data.hasSoil1 && !data.hasSoil2) return false;

    float soilAvg = 0.0f;
    if (data.hasSoil1 && data.hasSoil2) {
        soilAvg = (data.soilMoisture1 + data.soilMoisture2) * 0.5f;
    } else if (data.hasSoil1) {
        soilAvg = data.soilMoisture1;
    } else {
        soilAvg = data.soilMoisture2;
    }

    return soilAvg < (float)cfg.moistureThreshold;
}

bool shouldWaterNow(const DeviceSettings& cfg, const SensorData& data) {
    if (!cfg.valid) return false;
    bool manualDue = cfg.waterNowPending;
    bool scheduleDue = cfg.serverNowUtc > 0 &&
                       cfg.nextScheduledWaterUtc > 0 &&
                       cfg.serverNowUtc >= cfg.nextScheduledWaterUtc;
    bool autoDue = isAutoWaterDue(cfg, data);
    return manualDue || scheduleDue || autoDue;
}

bool hasEnoughWater(const SensorData& data) {
    return !data.hasWaterLevel || data.waterLevelOk;
}

void executeWatering(int durationSec) {
    if (durationSec < PUMP_MIN_SEC) durationSec = PUMP_MIN_SEC;
    if (durationSec > PUMP_MAX_SEC) durationSec = PUMP_MAX_SEC;

    Serial.printf("Podlewanie: Pompka GPIO %d na %d s\n", PIN_PUMP, durationSec);
    digitalWrite(PIN_PUMP, HIGH);

    unsigned long startMs = millis();
    unsigned long durationMs = (unsigned long)durationSec * 1000UL;
    while (millis() - startMs < durationMs) {
        toggleLed();
        delay(250);
    }

    digitalWrite(PIN_PUMP, LOW);
    setLed(true);
    Serial.println("Podlewanie: Zakończono.");
}
