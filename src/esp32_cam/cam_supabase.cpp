#include "cam_supabase.h"
#include "pins.h"
#include "config.h"
#include "debug_telemetry.h"
#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <stdio.h>
#include <string.h>

static String getSupabaseOrigin() {
    String url = String(SUPABASE_URL);
    int idx = url.indexOf("/rest/v1");
    if (idx != -1) {
        return url.substring(0, idx);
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

static String escapeJsonStr(const String& input) {
    String out;
    out.reserve(input.length() + 4);
    for (size_t i = 0; i < input.length(); i++) {
        char c = input[i];
        if (c == '"' || c == '\\') {
            out += '\\';
            out += c;
        } else if ((unsigned char)c >= 0x20) {
            out += c;
        }
    }
    return out;
}

bool ensureIntercomRegistered(const String& deviceId, String& outDeviceName) {
    outDeviceName = "Domofon " + deviceId;
    if (WiFi.status() != WL_CONNECTED) return false;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(10000);

    String url = getSupabaseOrigin() + "/rest/v1/devices?select=device_id,name,device_type&device_id=eq." + deviceId;
    if (!http.begin(client, url)) return false;

    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Accept", "application/json");

    int code = http.GET();
    String body = (code >= 200 && code < 300) ? http.getString() : "";
    http.end();

    if (code < 200 || code >= 300) {
        dbgEmitCloud("devices", "GET", code, "", "error");
        return false;
    }

    body.trim();
    if (body != "[]" && body.length() >= 5) {
        String parsedName = extractJsonRaw(body, "name");
        if (parsedName.length() > 0 && parsedName != "null") {
            outDeviceName = parsedName;
        }
        return true;
    }

    HTTPClient postHttp;
    postHttp.setTimeout(10000);
    String postUrl = getSupabaseOrigin() + "/rest/v1/devices";
    if (!postHttp.begin(client, postUrl)) return false;

    postHttp.addHeader("Content-Type", "application/json");
    postHttp.addHeader("apikey", SUPABASE_KEY);
    postHttp.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    postHttp.addHeader("Prefer", "return=minimal");

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"name\":\"" + escapeJsonStr(outDeviceName) + "\"" +
                     ",\"device_type\":\"intercom_cam\"" +
                     ",\"sleep_interval_min\":30" +
                     ",\"auto_water_enabled\":false" +
                     ",\"moisture_threshold\":35" +
                     ",\"water_duration_sec\":5" +
                     ",\"water_now_pending\":false}";

    int pCode = postHttp.POST(payload);
    postHttp.end();
    dbgEmitCloud("devices", "POST", pCode, payload, pCode >= 200 && pCode < 300 ? "registered" : "error");
    return pCode >= 200 && pCode < 300;
}

String uploadCameraJpeg(const String& deviceId, const String& objectName, const uint8_t* buf, size_t len) {
    if (WiFi.status() != WL_CONNECTED || buf == nullptr || len == 0) {
        return "";
    }

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(15000);

    String relPath = deviceId + "/" + objectName;
    String uploadUrl = getSupabaseOrigin() + "/storage/v1/object/intercom-media/" + relPath;
    if (!http.begin(client, uploadUrl)) {
        return "";
    }

    http.addHeader("Content-Type", "image/jpeg");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("x-upsert", "true");

    int code = http.POST((uint8_t*)buf, len);
    http.end();

    dbgEmitCloud("storage", "POST", code, relPath + " (" + String((unsigned)len) + " B)", code >= 200 && code < 300 ? "uploaded" : "error");
    if (code >= 200 && code < 300) {
        return getSupabaseOrigin() + "/storage/v1/object/public/intercom-media/" + relPath;
    }

    Serial.printf("Storage: Błąd uploadu JPEG (%d)\n", code);
    return "";
}

bool insertIntercomEvent(const String& deviceId, const char* eventType, const String& imageUrl) {
    if (WiFi.status() != WL_CONNECTED) return false;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(10000);

    String url = getSupabaseOrigin() + "/rest/v1/intercom_events";
    if (!http.begin(client, url)) return false;

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "return=minimal");

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"event_type\":\"" + String(eventType) + "\"";
    if (imageUrl.length() > 0) {
        payload += ",\"image_url\":\"" + escapeJsonStr(imageUrl) + "\"";
    }
    payload += "}";

    int code = http.POST(payload);
    http.end();
    dbgEmitCloud("intercom_events", "POST", code, payload, code >= 200 && code < 300 ? "saved" : "error");
    return code >= 200 && code < 300;
}

bool upsertIntercomStateAwake(
    const String& deviceId,
    const String& localIp,
    const String& snapshotUrl,
    int windowSec,
    bool isRing,
    int64_t serverNowUtc,
    int64_t& outAwakeUntilUtc
) {
    if (WiFi.status() != WL_CONNECTED) return false;
    if (windowSec < INTERCOM_MIN_WINDOW_SEC) windowSec = INTERCOM_MIN_WINDOW_SEC;
    if (windowSec > INTERCOM_MAX_WINDOW_SEC) windowSec = INTERCOM_MAX_WINDOW_SEC;

    outAwakeUntilUtc = serverNowUtc > 0 ? (serverNowUtc + (int64_t)windowSec) : 0;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(10000);

    String url = getSupabaseOrigin() + "/rest/v1/intercom_state?on_conflict=device_id";
    if (!http.begin(client, url)) return false;

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "resolution=merge-duplicates,return=minimal");

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"is_awake\":true" +
                     ",\"sleep_now_pending\":false" +
                     ",\"capture_now_pending\":false" +
                     ",\"local_ip\":\"" + escapeJsonStr(localIp) + "\"" +
                     ",\"awake_window_sec\":" + String(windowSec);
    if (outAwakeUntilUtc > 0) {
        payload += ",\"awake_until\":\"" + formatIsoUtc(outAwakeUntilUtc) + "\"";
    }
    if (isRing && serverNowUtc > 0) {
        payload += ",\"last_ring_at\":\"" + formatIsoUtc(serverNowUtc) + "\"";
    }
    if (snapshotUrl.length() > 0) {
        payload += ",\"last_snapshot_url\":\"" + escapeJsonStr(snapshotUrl) + "\"";
    }
    if (serverNowUtc > 0) {
        payload += ",\"updated_at\":\"" + formatIsoUtc(serverNowUtc) + "\"";
    }
    payload += "}";

    int code = http.POST(payload);
    http.end();
    dbgEmitCloud("intercom_state", "POST", code, payload, code >= 200 && code < 300 ? "awake" : "error");
    return code >= 200 && code < 300;
}

IntercomStateData fetchIntercomState(const String& deviceId) {
    IntercomStateData st;
    st.valid = false;
    st.isAwake = false;
    st.keepAwake = false;
    st.liveCloudEnabled = false;
    st.flashEnabled = false;
    st.captureNowPending = false;
    st.sleepNowPending = false;
    st.awakeWindowSec = INTERCOM_DEFAULT_WINDOW_SEC;
    st.awakeUntilUtc = 0;
    st.serverNowUtc = 0;

    if (WiFi.status() != WL_CONNECTED) return st;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(8000);

    String url = getSupabaseOrigin() + "/rest/v1/intercom_state?select=*&device_id=eq." + deviceId;
    if (!http.begin(client, url)) return st;

    const char* headerKeys[] = {"Date"};
    http.collectHeaders(headerKeys, 1);

    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Accept", "application/json");

    int code = http.GET();
    String body = (code >= 200 && code < 300) ? http.getString() : "";
    String dateHeader = http.header("Date");
    http.end();

    st.serverNowUtc = parseHttpDateUtc(dateHeader);
    if (code < 200 || code >= 300) {
        return st;
    }

    body.trim();
    if (body == "[]" || body.length() < 5) {
        return st;
    }

    st.valid = true;
    st.isAwake = extractJsonBool(body, "is_awake", false);
    st.keepAwake = extractJsonBool(body, "keep_awake", false);
    st.liveCloudEnabled = extractJsonBool(body, "live_cloud_enabled", false);
    st.flashEnabled = extractJsonBool(body, "flash_enabled", false);
    st.captureNowPending = extractJsonBool(body, "capture_now_pending", false);
    st.sleepNowPending = extractJsonBool(body, "sleep_now_pending", false);

    int win = extractJsonInt(body, "awake_window_sec", INTERCOM_DEFAULT_WINDOW_SEC);
    if (win < INTERCOM_MIN_WINDOW_SEC) win = INTERCOM_MIN_WINDOW_SEC;
    if (win > INTERCOM_MAX_WINDOW_SEC) win = INTERCOM_MAX_WINDOW_SEC;
    st.awakeWindowSec = win;

    String untilStr = extractJsonRaw(body, "awake_until");
    if (untilStr.length() > 0 && untilStr != "null") {
        st.awakeUntilUtc = parseIsoUtc(untilStr);
    }

    return st;
}

bool patchIntercomStateRaw(const String& deviceId, const String& jsonPayload) {
    if (WiFi.status() != WL_CONNECTED) return false;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(8000);

    String url = getSupabaseOrigin() + "/rest/v1/intercom_state?device_id=eq." + deviceId;
    if (!http.begin(client, url)) return false;

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);
    http.addHeader("Prefer", "return=minimal");

    int code = http.PATCH(jsonPayload);
    http.end();
    return code >= 200 && code < 300;
}

bool setIntercomSleeping(const String& deviceId) {
    return patchIntercomStateRaw(
        deviceId,
        "{\"is_awake\":false,\"keep_awake\":false,\"live_cloud_enabled\":false,\"sleep_now_pending\":false,\"flash_enabled\":false}"
    );
}

bool triggerIntercomPush(const String& deviceId, const String& deviceName, const char* eventType, const String& imageUrl) {
    if (WiFi.status() != WL_CONNECTED) return false;

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    http.setTimeout(10000);

    String url = getSupabaseOrigin() + "/functions/v1/notify-intercom-ring";
    if (!http.begin(client, url)) return false;

    http.addHeader("Content-Type", "application/json");
    http.addHeader("apikey", SUPABASE_KEY);
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_KEY);

    String payload = "{\"device_id\":\"" + deviceId + "\"" +
                     ",\"device_name\":\"" + escapeJsonStr(deviceName) + "\"" +
                     ",\"event_type\":\"" + String(eventType) + "\"" +
                     ",\"image_url\":\"" + escapeJsonStr(imageUrl) + "\"}";

    int code = http.POST(payload);
    String resp = (code >= 200 && code < 300) ? http.getString() : "";
    http.end();

    dbgEmitCloud("notify-intercom-ring", "POST", code, payload, resp);
    return code >= 200 && code < 300;
}
