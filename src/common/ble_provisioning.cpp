#include "ble_provisioning.h"
#include "wifi_manager_swgt.h"
#include "button_led.h"
#include "debug_telemetry.h"
#include "pins.h"
#include <WiFi.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

static volatile bool credentialsReceived = false;
static volatile bool rescanRequested = false;
static volatile bool clientConnectedEvent = false;
static volatile bool clientDisconnectedEvent = false;
static volatile int lastRxBytes = 0;
static String rxBuffer = "";
static String pendingPayload = "";
static BLECharacteristic* statusChar = nullptr;
static BLECharacteristic* wifiScanChar = nullptr;

static String escapeJsonBle(const String& input) {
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

static String scanWifiNetworksCompactJson() {
    WiFi.mode(WIFI_STA);
    WiFi.setTxPower(WIFI_TX_POWER_LEVEL);
    WiFi.disconnect(false);
    delay(100);

    int found = WiFi.scanNetworks(false, false);
    if (found <= 0) {
        WiFi.scanDelete();
        WiFi.mode(WIFI_OFF);
        delay(50);
        return "[]";
    }

    const int maxUnique = 10;
    String ssids[maxUnique];
    int rssis[maxUnique];
    int uniqueCount = 0;

    for (int i = 0; i < found; i++) {
        String ssid = WiFi.SSID(i);
        ssid.trim();
        if (ssid.length() == 0) continue;
        int rssi = WiFi.RSSI(i);

        int existingIdx = -1;
        for (int j = 0; j < uniqueCount; j++) {
            if (ssids[j] == ssid) {
                existingIdx = j;
                break;
            }
        }

        if (existingIdx != -1) {
            if (rssi > rssis[existingIdx]) {
                rssis[existingIdx] = rssi;
            }
        } else if (uniqueCount < maxUnique) {
            ssids[uniqueCount] = ssid;
            rssis[uniqueCount] = rssi;
            uniqueCount++;
        } else {
            int weakest = 0;
            for (int j = 1; j < uniqueCount; j++) {
                if (rssis[j] < rssis[weakest]) weakest = j;
            }
            if (rssi > rssis[weakest]) {
                ssids[weakest] = ssid;
                rssis[weakest] = rssi;
            }
        }
    }

    for (int i = 0; i < uniqueCount; i++) {
        for (int j = i + 1; j < uniqueCount; j++) {
            if (rssis[j] > rssis[i]) {
                int tmpR = rssis[i];
                rssis[i] = rssis[j];
                rssis[j] = tmpR;
                String tmpS = ssids[i];
                ssids[i] = ssids[j];
                ssids[j] = tmpS;
            }
        }
    }

    String json = "[";
    for (int i = 0; i < uniqueCount; i++) {
        String entry = String(i > 0 ? "," : "") +
                       "{\"s\":\"" + escapeJsonBle(ssids[i]) +
                       "\",\"r\":" + String(rssis[i]) + "}";
        if (json.length() + entry.length() + 1 > 460) {
            break;
        }
        json += entry;
    }
    json += "]";

    WiFi.scanDelete();
    WiFi.mode(WIFI_OFF);
    delay(50);

    Serial.printf("BLE: Zeskanowano %d sieci Wi-Fi 2.4 GHz (%d B)\n", uniqueCount, (int)json.length());
    return json;
}

static String extractJsonString(const String& json, const String& key) {
    String pattern = "\"" + key + "\"";
    int keyIdx = json.indexOf(pattern);
    if (keyIdx == -1) return "";
    int colonIdx = json.indexOf(':', keyIdx + pattern.length());
    if (colonIdx == -1) return "";
    int firstQuote = json.indexOf('"', colonIdx + 1);
    if (firstQuote == -1) return "";

    String result = "";
    bool escaped = false;
    for (int i = firstQuote + 1; i < (int)json.length(); i++) {
        char c = json[i];
        if (escaped) {
            result += c;
            escaped = false;
        } else if (c == '\\') {
            escaped = true;
        } else if (c == '"') {
            return result;
        } else {
            result += c;
        }
    }
    return "";
}

static void notifyStatus(const char* status) {
    if (statusChar != nullptr) {
        statusChar->setValue(std::string(status));
        statusChar->notify();
    }
}

class WifiConfigCallbacks : public BLECharacteristicCallbacks {
    void onWrite(BLECharacteristic* pCharacteristic) override {
        std::string val = pCharacteristic->getValue();
        if (val.empty()) return;

        lastRxBytes = (int)val.size();
        String chunk(val.c_str(), val.size());
        if (chunk.startsWith("{\"ssid\"")) {
            rxBuffer = chunk;
        } else {
            rxBuffer += chunk;
        }

        if (rxBuffer.length() > 512) {
            rxBuffer = "";
            return;
        }

        String trimmed = rxBuffer;
        trimmed.trim();
        if (trimmed.startsWith("{") && trimmed.endsWith("}")) {
            pendingPayload = trimmed;
            rxBuffer = "";
            credentialsReceived = true;
        }
    }
};

class WifiScanCallbacks : public BLECharacteristicCallbacks {
    void onWrite(BLECharacteristic* pCharacteristic) override {
        std::string val = pCharacteristic->getValue();
        if (val.empty()) return;
        String cmd(val.c_str(), val.size());
        cmd.trim();
        if (cmd == "SCAN") {
            rescanRequested = true;
        }
    }
};

class ProvisioningServerCallbacks : public BLEServerCallbacks {
    void onConnect(BLEServer* pServer) override {
        rxBuffer = "";
        clientConnectedEvent = true;
    }

    void onDisconnect(BLEServer* pServer) override {
        rxBuffer = "";
        clientDisconnectedEvent = true;
        BLEDevice::startAdvertising();
    }
};

bool runBleProvisioning(const String& deviceId, int maxAttempts, unsigned long timeoutMs) {
    credentialsReceived = false;
    rescanRequested = false;
    clientConnectedEvent = false;
    clientDisconnectedEvent = false;
    lastRxBytes = 0;
    rxBuffer = "";
    pendingPayload = "";
    statusChar = nullptr;
    wifiScanChar = nullptr;

    String cachedWifiJson = scanWifiNetworksCompactJson();

    Serial.printf("BLE: Tryb parowania (%s, max %d prób)\n", deviceId.c_str(), maxAttempts);
    dbgEmitBle("advertising", deviceId, 0);

    BLEDevice::init(deviceId.c_str());
    BLEDevice::setPower(ESP_PWR_LVL_N0);
    BLEDevice::setMTU(512);

    BLEServer* server = BLEDevice::createServer();
    static ProvisioningServerCallbacks serverCb;
    server->setCallbacks(&serverCb);

    BLEService* service = server->createService(BLE_SERVICE_UUID);

    BLECharacteristic* infoChar = service->createCharacteristic(
        BLE_CHAR_INFO_UUID,
        BLECharacteristic::PROPERTY_READ
    );
    String infoJson = "{\"device_id\":\"" + deviceId + "\",\"type\":\"" + String(SWGT_DEVICE_TYPE) + "\",\"fw\":\"1.1\"}";
    infoChar->setValue(std::string(infoJson.c_str()));

    BLECharacteristic* wifiChar = service->createCharacteristic(
        BLE_CHAR_WIFI_UUID,
        BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
    );
    static WifiConfigCallbacks wifiCb;
    wifiChar->setCallbacks(&wifiCb);

    statusChar = service->createCharacteristic(
        BLE_CHAR_STATUS_UUID,
        BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY
    );
    statusChar->addDescriptor(new BLE2902());
    statusChar->setValue("READY");

    wifiScanChar = service->createCharacteristic(
        BLE_CHAR_WIFI_SCAN_UUID,
        BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
    );
    static WifiScanCallbacks wifiScanCb;
    wifiScanChar->setCallbacks(&wifiScanCb);
    wifiScanChar->setValue(std::string(cachedWifiJson.c_str()));

    service->start();

    BLEAdvertising* advertising = BLEDevice::getAdvertising();
    advertising->addServiceUUID(BLE_SERVICE_UUID);
    advertising->setScanResponse(true);
    advertising->setMinPreferred(0x06);
    advertising->setMaxPreferred(0x12);
    BLEDevice::startAdvertising();

    unsigned long startMs = millis();
    unsigned long lastBlinkMs = 0;
    int failedAttempts = 0;
    bool provisioned = false;

    while (millis() - startMs < timeoutMs) {
        DebugCommand cmd = dbgPollCommand();
        if (cmd == DebugCommand::StopAction) {
            Serial.println("BLE: Przerwano komendą CMD:STOP.");
            dbgEmitBle("stopped", "CMD:STOP", failedAttempts);
            break;
        }

        unsigned long now = millis();
        if (now - lastBlinkMs >= 150) {
            toggleLed();
            lastBlinkMs = now;
        }

        if (clientConnectedEvent) {
            clientConnectedEvent = false;
            Serial.println("BLE: Klient połączony.");
            dbgEmitBle("connected", deviceId, failedAttempts);
        }

        if (clientDisconnectedEvent) {
            clientDisconnectedEvent = false;
            Serial.println("BLE: Klient rozłączony.");
            dbgEmitBle("disconnected", deviceId, failedAttempts);
        }

        if (rescanRequested) {
            rescanRequested = false;
            String refreshed = scanWifiNetworksCompactJson();
            if (wifiScanChar != nullptr) {
                wifiScanChar->setValue(std::string(refreshed.c_str()));
            }
        }

        if (lastRxBytes > 0) {
            int bytes = lastRxBytes;
            lastRxBytes = 0;
            Serial.printf("BLE: Odebrano pakiet (%d B)\n", bytes);
            dbgEmitBle("rx", String(bytes) + " B", failedAttempts);
        }

        if (credentialsReceived) {
            credentialsReceived = false;
            String payload = pendingPayload;
            pendingPayload = "";

            String ssid = extractJsonString(payload, "ssid");
            String pass = extractJsonString(payload, "pass");

            if (ssid.length() == 0) {
                notifyStatus("INVALID_DATA");
                dbgEmitBle("invalid_data", "pusty SSID", failedAttempts);
                continue;
            }

            Serial.printf("BLE: Próba parowania %d/%d (SSID: %s)\n", failedAttempts + 1, maxAttempts, ssid.c_str());
            dbgEmitBle("connecting", ssid, failedAttempts + 1);
            notifyStatus("CONNECTING");

            if (connectWiFiOnce(ssid, pass, WIFI_CONNECT_TIMEOUT_MS)) {
                saveWiFi(ssid, pass);
                notifyStatus("OK");
                Serial.println("BLE: Zapisano Wi-Fi i połączono.");
                dbgEmitBle("ok", ssid, failedAttempts + 1);
                delay(2000);
                provisioned = true;
                break;
            }

            disconnectWiFi();
            failedAttempts++;

            if (failedAttempts >= maxAttempts) {
                notifyStatus("MAX_ATTEMPTS");
                Serial.printf("BLE: Przekroczono limit %d prób parowania.\n", maxAttempts);
                dbgEmitBle("max_attempts", ssid, failedAttempts);
                delay(1500);
                break;
            }

            notifyStatus("WIFI_FAILED");
            Serial.printf("BLE: Błąd Wi-Fi (%d/%d).\n", failedAttempts, maxAttempts);
            dbgEmitBle("wifi_failed", ssid, failedAttempts);
        }

        delay(20);
    }

    BLEDevice::stopAdvertising();
    BLEDevice::deinit(true);
    statusChar = nullptr;
    wifiScanChar = nullptr;

    if (!provisioned) {
        Serial.println("BLE: Parowanie przerwane — przechodzę w uśpienie.");
        setLed(false);
    }

    return provisioned;
}
