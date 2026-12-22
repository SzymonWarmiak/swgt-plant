#include "ble_provisioning.h"
#include "wifi_manager_swgt.h"
#include "button_led.h"
#include "debug_telemetry.h"
#include "pins.h"
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

static volatile bool credentialsReceived = false;
static volatile bool clientConnectedEvent = false;
static volatile bool clientDisconnectedEvent = false;
static volatile int lastRxBytes = 0;
static String rxBuffer = "";
static String pendingPayload = "";
static BLECharacteristic* statusChar = nullptr;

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
    clientConnectedEvent = false;
    clientDisconnectedEvent = false;
    lastRxBytes = 0;
    rxBuffer = "";
    pendingPayload = "";
    statusChar = nullptr;

    Serial.printf("BLE: Tryb parowania (%s, max %d prób)\n", deviceId.c_str(), maxAttempts);
    dbgEmitBle("advertising", deviceId, 0);

    BLEDevice::init(deviceId.c_str());
    BLEDevice::setPower(ESP_PWR_LVL_N0);
    BLEDevice::setMTU(185);

    BLEServer* server = BLEDevice::createServer();
    static ProvisioningServerCallbacks serverCb;
    server->setCallbacks(&serverCb);

    BLEService* service = server->createService(BLE_SERVICE_UUID);

    BLECharacteristic* infoChar = service->createCharacteristic(
        BLE_CHAR_INFO_UUID,
        BLECharacteristic::PROPERTY_READ
    );
    String infoJson = "{\"device_id\":\"" + deviceId + "\",\"fw\":\"1.0\"}";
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

    if (!provisioned) {
        Serial.println("BLE: Parowanie przerwane — przechodzę w uśpienie.");
        setLed(false);
    }

    return provisioned;
}
