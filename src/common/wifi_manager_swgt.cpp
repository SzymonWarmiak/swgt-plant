#include "wifi_manager_swgt.h"
#include "pins.h"
#include "button_led.h"
#include "debug_telemetry.h"
#include <WiFi.h>
#include <Preferences.h>
#include <Ticker.h>
#include <esp_mac.h>
#include <stdio.h>

static const char* WIFI_PREFS_NS = "swgt_wifi";
static const char* ID_PREFS_NS = "swgt_id";
static const char* CFG_PREFS_NS = "swgt_cfg";
static Ticker wifiBlinker;

static void wifiTick() {
    toggleLed();
}

String getDeviceId() {
    Preferences prefs;
    if (prefs.begin(ID_PREFS_NS, false)) {
        String saved = prefs.getString("id", "");
        if (saved.length() >= 8 && saved.startsWith("SWGT-")) {
            prefs.end();
            return saved;
        }
        uint8_t mac[6] = {0};
        esp_read_mac(mac, ESP_MAC_WIFI_STA);
        char buf[16];
        snprintf(buf, sizeof(buf), "SWGT-%02X%02X", mac[4], mac[5]);
        String generated = String(buf);
        prefs.putString("id", generated);
        prefs.end();
        return generated;
    }

    uint8_t mac[6] = {0};
    esp_read_mac(mac, ESP_MAC_WIFI_STA);
    char buf[16];
    snprintf(buf, sizeof(buf), "SWGT-%02X%02X", mac[4], mac[5]);
    return String(buf);
}

bool hasSavedWiFi() {
    Preferences prefs;
    if (!prefs.begin(WIFI_PREFS_NS, true)) {
        return false;
    }
    String ssid = prefs.getString("ssid", "");
    prefs.end();
    return ssid.length() > 0;
}

bool loadWiFi(String& ssid, String& pass) {
    Preferences prefs;
    if (!prefs.begin(WIFI_PREFS_NS, true)) {
        return false;
    }
    ssid = prefs.getString("ssid", "");
    pass = prefs.getString("pass", "");
    prefs.end();
    return ssid.length() > 0;
}

void saveWiFi(const String& ssid, const String& pass) {
    Preferences prefs;
    if (prefs.begin(WIFI_PREFS_NS, false)) {
        prefs.putString("ssid", ssid);
        prefs.putString("pass", pass);
        prefs.end();
    }
}

void clearWiFi() {
    Preferences prefs;
    if (prefs.begin(WIFI_PREFS_NS, false)) {
        prefs.clear();
        prefs.end();
    }
}

int loadSleepMinutes() {
    Preferences prefs;
    if (!prefs.begin(CFG_PREFS_NS, true)) {
        return SLEEP_DEFAULT_MINUTES;
    }
    int minutes = prefs.getInt("sleep_min", SLEEP_DEFAULT_MINUTES);
    prefs.end();
    if (minutes < SLEEP_MIN_MINUTES) minutes = SLEEP_MIN_MINUTES;
    if (minutes > SLEEP_MAX_MINUTES) minutes = SLEEP_MAX_MINUTES;
    return minutes;
}

void saveSleepMinutes(int minutes) {
    if (minutes < SLEEP_MIN_MINUTES) minutes = SLEEP_MIN_MINUTES;
    if (minutes > SLEEP_MAX_MINUTES) minutes = SLEEP_MAX_MINUTES;
    Preferences prefs;
    if (prefs.begin(CFG_PREFS_NS, false)) {
        if (prefs.getInt("sleep_min", -1) != minutes) {
            prefs.putInt("sleep_min", minutes);
        }
        prefs.end();
    }
}

bool connectWiFiOnce(const String& ssid, const String& pass, unsigned long timeoutMs) {
    wifiBlinker.attach(0.1, wifiTick);

    WiFi.mode(WIFI_STA);
    WiFi.setTxPower(WIFI_TX_POWER_LEVEL);
    WiFi.disconnect(false);
    delay(100);

    Serial.printf("WiFi: Łączenie z %s...\n", ssid.c_str());
    dbgEmitWifi("connecting", ssid, "", 0, 1);
    WiFi.begin(ssid.c_str(), pass.c_str());

    unsigned long startMs = millis();
    while (WiFi.status() != WL_CONNECTED && (millis() - startMs < timeoutMs)) {
        dbgPollCommand();
        delay(200);
    }

    wifiBlinker.detach();

    if (WiFi.status() != WL_CONNECTED) {
        setLed(false);
        dbgEmitWifi("failed", ssid, "", 0, 1);
        return false;
    }

    String ip = WiFi.localIP().toString();
    int rssi = WiFi.RSSI();
    Serial.printf("WiFi: Połączono (%s, RSSI %d dBm)\n", ip.c_str(), rssi);
    dbgEmitWifi("connected", ssid, ip, rssi, 1);
    setLed(true);
    return true;
}

bool reconnectSavedWiFiWithRetries(int maxRetries) {
    String ssid;
    String pass;
    if (!loadWiFi(ssid, pass)) {
        return false;
    }

    for (int attempt = 1; attempt <= maxRetries; attempt++) {
        Serial.printf("WiFi: Próba %d/%d...\n", attempt, maxRetries);
        dbgEmitWifi("connecting", ssid, "", 0, attempt);
        if (connectWiFiOnce(ssid, pass, WIFI_CONNECT_TIMEOUT_MS)) {
            return true;
        }
        if (attempt == 1) {
            dbgEmitWifiScan();
        }
        disconnectWiFi();
        if (attempt < maxRetries) {
            delay(WIFI_RETRY_DELAY_MS);
        }
    }

    Serial.println("WiFi: Wszystkie próby połączenia nieudane.");
    dbgEmitWifi("failed_all", ssid, "", 0, maxRetries);
    return false;
}

void disconnectWiFi() {
    WiFi.disconnect(true);
    WiFi.mode(WIFI_OFF);
    dbgEmitWifi("disconnected", "", "", 0, 0);
}
