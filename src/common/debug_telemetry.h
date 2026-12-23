#ifndef DEBUG_TELEMETRY_H
#define DEBUG_TELEMETRY_H

#include <Arduino.h>
#ifndef SWGT_DEVICE_CAM
#include "../weather_station/sensors.h"
#include "../weather_station/supabase_client.h"
#endif

enum class DebugCommand {
    None,
    Ping,
    ScanWiFi,
    RunCycle,
    ReadSensors,
    StartBle,
    TriggerWater,
    FactoryReset,
    ForceSleep,
    StopAction
};

void dbgInit(const String& deviceId, int bootCount);
bool dbgIsNoSleep();
void dbgSetNoSleep(bool enabled);
DebugCommand dbgPollCommand();
void dbgEmitState(const char* state, const char* detail);
void dbgEmitWakeup(const char* wakeupLabel);
void dbgEmitWifiScan();
void dbgEmitWifi(const char* status, const String& ssid, const String& ip, int rssi, int attempt);
void dbgEmitBle(const char* status, const String& info, int attempt);
void dbgEmitCloud(const char* endpoint, const char* method, int httpCode, const String& txJson, const String& rxSummary);
void dbgEmitButtons(bool sw1, bool sw2, const char* action);

#ifndef SWGT_DEVICE_CAM
void dbgEmitSensors(const SensorData& data);
void dbgEmitConfig(const DeviceSettings& cfg);
void dbgEmitPump(bool active, int durationSec, const char* reason, bool waterOk);
#else
void dbgEmitCam(bool ok, int bytes, const char* status, const String& url, const String& localIp, int remSec);
#endif

#endif
