#include "debug_telemetry.h"
#include "pins.h"
#include <WiFi.h>
#include <math.h>

static String gDeviceId = "";
static int gBootCount = 0;
#ifdef SWGT_DEBUG_NOSLEEP
static bool gNoSleep = true;
#else
static bool gNoSleep = false;
#endif
static String gCmdBuf = "";

static String jsonEscape(const String& input) {
    String out;
    out.reserve(input.length() + 8);
    for (size_t i = 0; i < input.length(); i++) {
        char c = input[i];
        if (c == '"' || c == '\\') {
            out += '\\';
            out += c;
        } else if (c == '\n') {
            out += "\\n";
        } else if (c == '\r') {
            out += "\\r";
        } else if (c == '\t') {
            out += "\\t";
        } else if ((unsigned char)c >= 0x20) {
            out += c;
        }
    }
    return out;
}

static void emitLine(const String& json) {
    Serial.print("@DBG|");
    Serial.println(json);
    Serial.flush();
}

void dbgInit(const String& deviceId, int bootCount) {
    gDeviceId = deviceId;
    gBootCount = bootCount;
    gCmdBuf = "";
}

bool dbgIsNoSleep() {
    return gNoSleep;
}

void dbgSetNoSleep(bool enabled) {
    gNoSleep = enabled;
    String j = "{\"t\":\"mode\",\"noSleep\":";
    j += gNoSleep ? "true" : "false";
    j += ",\"ms\":";
    j += String(millis());
    j += "}";
    emitLine(j);
}

static DebugCommand parseLine(String line) {
    line.trim();
    if (line.length() == 0) return DebugCommand::None;

    if (line == "CMD:PING") {
        String j = "{\"t\":\"pong\",\"id\":\"" + jsonEscape(gDeviceId) + "\",\"boot\":" + String(gBootCount) +
                   ",\"noSleep\":" + String(gNoSleep ? "true" : "false") + ",\"ms\":" + String(millis()) + "}";
        emitLine(j);
        return DebugCommand::Ping;
    }
    if (line == "CMD:NOSLEEP=1") {
        dbgSetNoSleep(true);
        return DebugCommand::None;
    }
    if (line == "CMD:NOSLEEP=0") {
        dbgSetNoSleep(false);
        return DebugCommand::None;
    }
    if (line == "CMD:SCAN_WIFI") return DebugCommand::ScanWiFi;
    if (line == "CMD:CYCLE") return DebugCommand::RunCycle;
    if (line == "CMD:SENSORS") return DebugCommand::ReadSensors;
    if (line == "CMD:BLE") return DebugCommand::StartBle;
    if (line == "CMD:WATER") return DebugCommand::TriggerWater;
    if (line == "CMD:FACTORY_RESET") return DebugCommand::FactoryReset;
    if (line == "CMD:SLEEP") return DebugCommand::ForceSleep;
    if (line == "CMD:STOP") return DebugCommand::StopAction;
    return DebugCommand::None;
}

DebugCommand dbgPollCommand() {
    while (Serial.available() > 0) {
        char c = (char)Serial.read();
        if (c == '\n' || c == '\r') {
            if (gCmdBuf.length() > 0) {
                String line = gCmdBuf;
                gCmdBuf = "";
                DebugCommand cmd = parseLine(line);
                if (cmd != DebugCommand::None) {
                    return cmd;
                }
            }
        } else if (gCmdBuf.length() < 96) {
            gCmdBuf += c;
        }
    }
    return DebugCommand::None;
}

void dbgEmitState(const char* state, const char* detail) {
    String j = "{\"t\":\"fsm\",\"state\":\"" + jsonEscape(String(state)) +
               "\",\"detail\":\"" + jsonEscape(String(detail ? detail : "")) +
               "\",\"id\":\"" + jsonEscape(gDeviceId) +
               "\",\"boot\":" + String(gBootCount) +
               ",\"noSleep\":" + String(gNoSleep ? "true" : "false") +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

void dbgEmitWakeup(const char* wakeupLabel) {
    String j = "{\"t\":\"wake\",\"label\":\"" + jsonEscape(String(wakeupLabel ? wakeupLabel : "")) +
               "\",\"id\":\"" + jsonEscape(gDeviceId) +
               "\",\"boot\":" + String(gBootCount) +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

void dbgEmitWifiScan() {
    wifi_mode_t prevMode = WiFi.getMode();
    if (prevMode == WIFI_OFF) {
        WiFi.mode(WIFI_STA);
        WiFi.setTxPower(WIFI_TX_POWER_LEVEL);
        delay(80);
    }

    Serial.println("WiFi: Skanowanie sieci 2.4 GHz...");
    int n = WiFi.scanNetworks(false, true);
    int limit = n > 12 ? 12 : n;
    if (limit < 0) limit = 0;

    int idx[12];
    for (int i = 0; i < limit; i++) idx[i] = i;
    for (int i = 0; i < limit; i++) {
        for (int k = i + 1; k < limit; k++) {
            if (WiFi.RSSI(idx[k]) > WiFi.RSSI(idx[i])) {
                int tmp = idx[i];
                idx[i] = idx[k];
                idx[k] = tmp;
            }
        }
    }

    String j = "{\"t\":\"wifi_scan\",\"count\":" + String(n < 0 ? 0 : n) + ",\"nets\":[";
    for (int i = 0; i < limit; i++) {
        int s = idx[i];
        if (i > 0) j += ",";
        j += "{\"ssid\":\"" + jsonEscape(WiFi.SSID(s)) +
             "\",\"rssi\":" + String(WiFi.RSSI(s)) +
             ",\"ch\":" + String(WiFi.channel(s)) +
             ",\"enc\":" + String((int)WiFi.encryptionType(s)) + "}";
    }
    j += "],\"ms\":" + String(millis()) + "}";
    WiFi.scanDelete();
    emitLine(j);
}

void dbgEmitWifi(const char* status, const String& ssid, const String& ip, int rssi, int attempt) {
    String j = "{\"t\":\"wifi\",\"status\":\"" + jsonEscape(String(status)) +
               "\",\"ssid\":\"" + jsonEscape(ssid) +
               "\",\"ip\":\"" + jsonEscape(ip) +
               "\",\"rssi\":" + String(rssi) +
               ",\"attempt\":" + String(attempt) +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

void dbgEmitBle(const char* status, const String& info, int attempt) {
    String j = "{\"t\":\"ble\",\"status\":\"" + jsonEscape(String(status)) +
               "\",\"info\":\"" + jsonEscape(info) +
               "\",\"attempt\":" + String(attempt) +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

#ifndef SWGT_DEVICE_CAM
void dbgEmitSensors(const SensorData& data) {
    String j = "{\"t\":\"sensors\",\"bmpOk\":" + String(data.bmpOk ? "true" : "false") +
               ",\"temp\":" + String(isnan(data.temperature) ? 0.0f : data.temperature, 2) +
               ",\"pres\":" + String(isnan(data.pressure) ? 0.0f : data.pressure, 2) +
               ",\"hum\":" + String(isnan(data.humidity) ? 0.0f : data.humidity, 1) +
               ",\"dhtFresh\":" + String(data.dhtFresh ? "true" : "false") +
               ",\"hasSoil1\":" + String(data.hasSoil1 ? "true" : "false") +
               ",\"soil1\":" + String(data.soilMoisture1, 1) +
               ",\"soil1Raw\":" + String(data.soilRaw1) +
               ",\"hasSoil2\":" + String(data.hasSoil2 ? "true" : "false") +
               ",\"soil2\":" + String(data.soilMoisture2, 1) +
               ",\"soil2Raw\":" + String(data.soilRaw2) +
               ",\"hasWater\":" + String(data.hasWaterLevel ? "true" : "false") +
               ",\"waterOk\":" + String(data.waterLevelOk ? "true" : "false") +
               ",\"valid\":" + String(data.isValid ? "true" : "false") +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}
#endif

void dbgEmitCloud(const char* endpoint, const char* method, int httpCode, const String& txJson, const String& rxSummary) {
    String j = "{\"t\":\"cloud\",\"ep\":\"" + jsonEscape(String(endpoint)) +
               "\",\"method\":\"" + jsonEscape(String(method)) +
               "\",\"http\":" + String(httpCode) +
               ",\"tx\":\"" + jsonEscape(txJson) +
               "\",\"rx\":\"" + jsonEscape(rxSummary) +
               "\",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

#ifndef SWGT_DEVICE_CAM
void dbgEmitConfig(const DeviceSettings& cfg) {
    String j = "{\"t\":\"cfg\",\"valid\":" + String(cfg.valid ? "true" : "false") +
               ",\"sleepMin\":" + String(cfg.sleepIntervalMin) +
               ",\"auto\":" + String(cfg.autoWaterEnabled ? "true" : "false") +
               ",\"thr\":" + String(cfg.moistureThreshold) +
               ",\"dur\":" + String(cfg.waterDurationSec) +
               ",\"pending\":" + String(cfg.waterNowPending ? "true" : "false") +
               ",\"intH\":" + String(cfg.waterIntervalHours) +
               ",\"nextUtc\":" + String((long)cfg.nextScheduledWaterUtc) +
               ",\"nowUtc\":" + String((long)cfg.serverNowUtc) +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}

void dbgEmitPump(bool active, int durationSec, const char* reason, bool waterOk) {
    String j = "{\"t\":\"pump\",\"active\":" + String(active ? "true" : "false") +
               ",\"sec\":" + String(durationSec) +
               ",\"reason\":\"" + jsonEscape(String(reason ? reason : "")) +
               "\",\"waterOk\":" + String(waterOk ? "true" : "false") +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}
#else
void dbgEmitCam(bool ok, int bytes, const char* status, const String& url, const String& localIp, int remSec) {
    String j = "{\"t\":\"cam\",\"ok\":" + String(ok ? "true" : "false") +
               ",\"bytes\":" + String(bytes) +
               ",\"status\":\"" + jsonEscape(String(status ? status : "")) +
               "\",\"url\":\"" + jsonEscape(url) +
               "\",\"ip\":\"" + jsonEscape(localIp) +
               "\",\"remSec\":" + String(remSec) +
               ",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}
#endif

void dbgEmitButtons(bool sw1, bool sw2, const char* action) {
    String j = "{\"t\":\"btn\",\"sw1\":" + String(sw1 ? "true" : "false") +
               ",\"sw2\":" + String(sw2 ? "true" : "false") +
               ",\"action\":\"" + jsonEscape(String(action ? action : "")) +
               "\",\"ms\":" + String(millis()) + "}";
    emitLine(j);
}
