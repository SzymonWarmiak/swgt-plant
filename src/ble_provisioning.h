#ifndef BLE_PROVISIONING_H
#define BLE_PROVISIONING_H

#include <Arduino.h>

#define BLE_SERVICE_UUID      "9a500001-7377-6774-0000-000000000001"
#define BLE_CHAR_INFO_UUID    "9a500002-7377-6774-0000-000000000001"
#define BLE_CHAR_WIFI_UUID    "9a500003-7377-6774-0000-000000000001"
#define BLE_CHAR_STATUS_UUID  "9a500004-7377-6774-0000-000000000001"

bool runBleProvisioning(const String& deviceId, int maxAttempts, unsigned long timeoutMs);

#endif
