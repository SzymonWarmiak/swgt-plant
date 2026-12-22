#include "supabase_client.h"
#include "pins.h"
#include "config.h"
#include "debug_telemetry.h"
#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <stdio.h>
#include <string.h>

static String getDevicesBaseUrl() {
    String url = String(SUPABASE_URL);
    int idx = url.lastIndexOf("/measurements");
    if (idx != -1) {
        return url.substring(0, idx) + "/devices";
    }
    return url;
}

static int64_t toUnixTimeUtc(int year, int month, int day, int hour, int minute, int second) {
    int y = year - (month <= 2 ? 1 : 0);
    int era = (y >= 0 ? y : y - 399) / 400;
    unsigned yoe = (unsigned)(y - era * 400);
    unsigned doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + (unsigned)day - 1;
    unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    int64_t days = (int64_t)era * 146097 + (int64_t)doe - 719468;
    return days * 86400LL + hour * 3600LL + minute * 60LL + second;
}

static String formatIsoUtc(int64_t epoch) {
    int64_t days = epoch / 86400LL;
    int64_t rem = epoch % 86400LL;
    if (rem < 0) {
        rem += 86400LL;
        days -= 1;
    }
    int hour = (int)(rem / 3600LL);
    int minute = (int)((rem % 3600LL) / 60LL);
    int second = (int)(rem % 60LL);

    int64_t z = days + 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    unsigned doe = (unsigned)(z - era * 146097);
    unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int y = (int)yoe + (int)era * 400;
    unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    unsigned mp = (5 * doy + 2) / 153;
    unsigned day = doy - (153 * mp + 2) / 5 + 1;
    unsigned month = mp + (mp < 10 ? 3 : -9);
    y += (month <= 2 ? 1 : 0);

    char buf[32];
    snprintf(buf, sizeof(buf), "%04d-%02u-%02uT%02d:%02d:%02dZ", y, month, day, hour, minute, second);
    return String(buf);
}

static int64_t parseHttpDateUtc(const String& dateHeader) {
    if (dateHeader.length() < 20) return 0;
    char dow[8] = {0};
    char monStr[8] = {0};
    int day = 0, year = 0, hh = 0, mm = 0, ss = 0;
    if (sscanf(dateHeader.c_str(), "%3s, %d %3s %d %d:%d:%d", dow, &day, monStr, &year, &hh, &mm, &ss) != 7) {
        return 0;
    }
    static const char* months[12] = {
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    };
    int month = 0;
    for (int i = 0; i < 12; i++) {
        if (strncmp(monStr, months[i], 3) == 0) {
            month = i + 1;
            break;
        }
    }
    if (month == 0) return 0;
    return toUnixTimeUtc(year, month, day, hh, mm, ss);
}

static int64_t parseIsoUtc(const String& iso) {
    if (iso.length() < 19) return 0;
    int year = 0, month = 0, day = 0, hh = 0, mm = 0, ss = 0;
    if (sscanf(iso.c_str(), "%d-%d-%dT%d:%d:%d", &year, &month, &day, &hh, &mm, &ss) != 6) {
        return 0;
    }
    return toUnixTimeUtc(year, month, day, hh, mm, ss);
}

static String extractJsonRaw(const String& json, const String& key) {
    String pattern = "\"" + key + "\":";
    int idx = json.indexOf(pattern);
    if (idx == -1) return "";
    int start = idx + pattern.length();
    while (start < (int)json.length() && (json[start] == ' ' || json[start] == '\t')) {
        start++;
    }
    if (start >= (int)json.length()) return "";

    if (json[start] == '"') {
        int end = json.indexOf('"', start + 1);
        if (end == -1) return "";
        return json.substring(start + 1, end);
    }

    int end = start;
    while (end < (int)json.length() && json[end] != ',' && json[end] != '}' && json[end] != ']') {
        end++;
    }
    String val = json.substring(start, end);
    val.trim();
    return val;
}

static bool extractJsonBool(const String& json, const String& key, bool fallback) {
    String val = extractJsonRaw(json, key);
    if (val == "true") return true;
    if (val == "false") return false;
    return fallback;
}

static int extractJsonInt(const String& json, const String& key, int fallback) {
    String val = extractJsonRaw(json, key);
    if (val.length() == 0 || val == "null") return fallback;
    return val.toInt();
}

static bool registerDevice(const String& deviceId) {
    WiFiClientSecure client;
    client.setInsecure();

    HTTPClient http;
    http.setTimeout(10000);
    if (!http.begin(client, getDevicesBaseUrl())) {
        return false;
    }

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "return=minimal");

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"name\":\"Doniczka " + deviceId + "\"" +
                     ",\"device_type\":\"plant_station\"" +
                     ",\"sleep_interval_min\":" + String(SLEEP_DEFAULT_MINUTES) +
                     ",\"auto_water_enabled\":false" +
                     ",\"moisture_threshold\":35" +
                     ",\"water_duration_sec\":5" +
                     ",\"water_now_pending\":false}";

    int code = http.POST(payload);
    http.end();
    dbgEmitCloud("devices", "POST", code, payload, code >= 200 && code < 300 ? "registered" : "error");
    return code >= 200 && code < 300;
}

bool uploadMeasurement(const String& deviceId, const SensorData& data) {
    if (WiFi.status() != WL_CONNECTED) {
        return false;
    }

    WiFiClientSecure client;
    client.setInsecure();

    HTTPClient http;
    http.setTimeout(10000);
    if (!http.begin(client, SUPABASE_URL)) {
        return false;
    }

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "return=minimal");

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"temperature\":" + String(data.temperature, 2) +
                     ",\"pressure\":" + String(data.pressure, 2) +
                     ",\"humidity\":" + String(data.humidity, 2);

    if (data.hasSoil1) {
        payload += ",\"soil_moisture_1\":" + String(data.soilMoisture1, 1);
    }
    if (data.hasSoil2) {
        payload += ",\"soil_moisture_2\":" + String(data.soilMoisture2, 1);
    }
    if (data.hasWaterLevel) {
        payload += String(",\"water_level_ok\":") + (data.waterLevelOk ? "true" : "false");
    }
    payload += "}";

    int code = http.POST(payload);
    http.end();
    dbgEmitCloud("measurements", "POST", code, payload, code >= 200 && code < 300 ? "saved" : "error");

    if (code >= 200 && code < 300) {
        return true;
    }

    Serial.printf("Supabase: Błąd HTTP measurements (%d)\n", code);
    return false;
}

DeviceSettings fetchOrRegisterDevice(const String& deviceId) {
    DeviceSettings settings;
    settings.valid = false;
    settings.deviceType = "plant_station";
    settings.sleepIntervalMin = SLEEP_DEFAULT_MINUTES;
    settings.autoWaterEnabled = false;
    settings.moistureThreshold = 35;
    settings.waterDurationSec = 5;
    settings.waterNowPending = false;
    settings.waterIntervalHours = 0;
    settings.nextScheduledWaterUtc = 0;
    settings.serverNowUtc = 0;

    if (WiFi.status() != WL_CONNECTED) {
        return settings;
    }

    WiFiClientSecure client;
    client.setInsecure();

    HTTPClient http;
    http.setTimeout(10000);
    String url = getDevicesBaseUrl() + "?select=*&device_id=eq." + deviceId;
    if (!http.begin(client, url)) {
        return settings;
    }

    const char* headerKeys[] = {"Date"};
    http.collectHeaders(headerKeys, 1);

    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Accept", "application/json");

    int code = http.GET();
    String body = (code >= 200 && code < 300) ? http.getString() : "";
    String dateHeader = http.header("Date");
    http.end();

    settings.serverNowUtc = parseHttpDateUtc(dateHeader);

    if (code < 200 || code >= 300) {
        Serial.printf("Supabase: Błąd HTTP devices GET (%d)\n", code);
        dbgEmitCloud("devices", "GET", code, "", "error");
        return settings;
    }

    body.trim();
    dbgEmitCloud("devices", "GET", code, "", body);
    if (body == "[]" || body.length() < 5) {
        Serial.println("Supabase: Rejestracja nowego urządzenia...");
        if (registerDevice(deviceId)) {
            settings.valid = true;
        }
        dbgEmitConfig(settings);
        return settings;
    }

    settings.valid = true;
    String parsedType = extractJsonRaw(body, "device_type");
    if (parsedType.length() > 0 && parsedType != "null") {
        settings.deviceType = parsedType;
    }
    int sleepMin = extractJsonInt(body, "sleep_interval_min", SLEEP_DEFAULT_MINUTES);
    if (sleepMin < SLEEP_MIN_MINUTES) sleepMin = SLEEP_MIN_MINUTES;
    if (sleepMin > SLEEP_MAX_MINUTES) sleepMin = SLEEP_MAX_MINUTES;
    settings.sleepIntervalMin = sleepMin;
    settings.autoWaterEnabled = extractJsonBool(body, "auto_water_enabled", false);
    settings.moistureThreshold = extractJsonInt(body, "moisture_threshold", 35);
    int duration = extractJsonInt(body, "water_duration_sec", 5);
    if (duration < PUMP_MIN_SEC) duration = PUMP_MIN_SEC;
    if (duration > PUMP_MAX_SEC) duration = PUMP_MAX_SEC;
    settings.waterDurationSec = duration;
    settings.waterNowPending = extractJsonBool(body, "water_now_pending", false);
    settings.waterIntervalHours = extractJsonInt(body, "water_interval_hours", 0);

    String nextStr = extractJsonRaw(body, "next_scheduled_water_at");
    if (nextStr.length() > 0 && nextStr != "null") {
        settings.nextScheduledWaterUtc = parseIsoUtc(nextStr);
    }

    dbgEmitConfig(settings);
    return settings;
}

bool reportWateringDone(const String& deviceId, const DeviceSettings& settings) {
    if (WiFi.status() != WL_CONNECTED) {
        return false;
    }

    WiFiClientSecure client;
    client.setInsecure();

    HTTPClient http;
    http.setTimeout(10000);
    String url = getDevicesBaseUrl() + "?device_id=eq." + deviceId;
    if (!http.begin(client, url)) {
        return false;
    }

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "return=minimal");

    String payload = "{\"water_now_pending\":false";
    if (settings.serverNowUtc > 0) {
        payload += ",\"last_watered_at\":\"" + formatIsoUtc(settings.serverNowUtc) + "\"";
        if (settings.waterIntervalHours > 0) {
            int64_t nextUtc = settings.serverNowUtc + (int64_t)settings.waterIntervalHours * 3600LL;
            payload += ",\"next_scheduled_water_at\":\"" + formatIsoUtc(nextUtc) + "\"";
        }
    }
    payload += "}";

    int code = http.PATCH(payload);
    http.end();
    dbgEmitCloud("devices", "PATCH", code, payload, code >= 200 && code < 300 ? "updated" : "error");

    if (code >= 200 && code < 300) {
        return true;
    }

    Serial.printf("Supabase: Błąd HTTP devices PATCH (%d)\n", code);
    return false;
}
