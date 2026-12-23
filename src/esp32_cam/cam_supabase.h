#ifndef CAM_SUPABASE_H
#define CAM_SUPABASE_H

#include <Arduino.h>
#include <stdint.h>

struct IntercomStateData {
    bool valid;
    bool isAwake;
    bool keepAwake;
    bool liveCloudEnabled;
    bool flashEnabled;
    bool captureNowPending;
    bool sleepNowPending;
    int awakeWindowSec;
    int64_t awakeUntilUtc;
    int64_t serverNowUtc;
};

bool ensureIntercomRegistered(const String& deviceId, String& outDeviceName);
String uploadCameraJpeg(const String& deviceId, const String& objectName, const uint8_t* buf, size_t len);
bool insertIntercomEvent(const String& deviceId, const char* eventType, const String& imageUrl);
bool upsertIntercomStateAwake(
    const String& deviceId,
    const String& localIp,
    const String& snapshotUrl,
    int windowSec,
    bool isRing,
    int64_t serverNowUtc,
    int64_t& outAwakeUntilUtc
);
IntercomStateData fetchIntercomState(const String& deviceId);
bool patchIntercomStateRaw(const String& deviceId, const String& jsonPayload);
bool setIntercomSleeping(const String& deviceId);
bool triggerIntercomPush(const String& deviceId, const String& deviceName, const char* eventType, const String& imageUrl);

#endif
