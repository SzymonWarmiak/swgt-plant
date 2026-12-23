#ifndef WIFI_MANAGER_SWGT_H
#define WIFI_MANAGER_SWGT_H

#include <Arduino.h>

String getDeviceId();
bool hasSavedWiFi();
bool loadWiFi(String& ssid, String& pass);
void saveWiFi(const String& ssid, const String& pass);
void clearWiFi();
int loadSleepMinutes();
void saveSleepMinutes(int minutes);
bool connectWiFiOnce(const String& ssid, const String& pass, unsigned long timeoutMs);
bool reconnectSavedWiFiWithRetries(int maxRetries);
void disconnectWiFi();

#endif
