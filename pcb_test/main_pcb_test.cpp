#include <Arduino.h>
#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <Wire.h>
#include <Adafruit_BMP280.h>
#include <DHT.h>
#include "pins.h"

#define PIN_SW2 4
#define DHTTYPE DHT11

enum OutputMode {
    MODE_OFF = 0,
    MODE_ON = 1,
    MODE_BLINK = 2,
    MODE_PULSE = 3
};

static WebServer server(80);
static Adafruit_BMP280 bmp;
static DHT dht(PIN_DHT, DHTTYPE);

static OutputMode ledMode = MODE_BLINK;
static bool ledState = false;
static unsigned long ledPeriodMs = 500;
static unsigned long ledLastToggleMs = 0;

static OutputMode mosMode = MODE_OFF;
static bool mosDesiredOn = false;
static unsigned long mosPeriodMs = 2000;
static unsigned long mosLastToggleMs = 0;
static unsigned long mosPulseStartMs = 0;
static unsigned long mosOnStartMs = 0;
static unsigned long mosLastRampTickMs = 0;
static int mosTargetPct = 100;
static int mosCurrentDuty = 0;
static unsigned long mosRampMs = 600;

static bool sw1RawPrev = false;
static bool sw1Pressed = false;
static unsigned long sw1LastChangeMs = 0;
static uint32_t sw1Count = 0;

static bool sw2RawPrev = false;
static bool sw2Pressed = false;
static unsigned long sw2LastChangeMs = 0;
static uint32_t sw2Count = 0;

static bool waterLow = false;

static int soil1Raw = 0;
static int soil1Mv = 0;
static float soil1Pct = 0.0f;

static int soil2Raw = 0;
static int soil2Mv = 0;
static float soil2Pct = 0.0f;

static bool bmpOk = false;
static uint8_t bmpAddr = 0;
static float bmpTemp = NAN;
static float bmpPres = NAN;
static String i2cList = "";

static bool dhtOk = false;
static float dhtHum = NAN;
static float dhtTemp = NAN;

static unsigned long lastSoilMs = 0;
static unsigned long lastBmpMs = 0;
static unsigned long lastDhtMs = 0;
static unsigned long lastLogMs = 0;
static bool staWasConnected = false;

static float adcToPercent(int raw) {
    float pct = 100.0f * (float)(SOIL_ADC_DRY - raw) / (float)(SOIL_ADC_DRY - SOIL_ADC_WET);
    if (pct < 0.0f) return 0.0f;
    if (pct > 100.0f) return 100.0f;
    return pct;
}

static const char* modeName(OutputMode m) {
    switch (m) {
        case MODE_ON: return "on";
        case MODE_BLINK: return "blink";
        case MODE_PULSE: return "pulse";
        default: return "off";
    }
}

static void applyLed(bool state) {
    ledState = state;
    digitalWrite(PIN_LED_STATUS, state ? HIGH : LOW);
}

static void setMosPwmDuty(int duty) {
    if (duty < 0) duty = 0;
    if (duty > 255) duty = 255;
    mosCurrentDuty = duty;
    ledcWrite(0, (uint32_t)duty);
}

static void applyMos(bool state) {
    if (state && !mosDesiredOn) {
        mosDesiredOn = true;
        mosOnStartMs = millis();
        int targetDuty = (mosTargetPct * 255) / 100;
        if (mosRampMs == 0) {
            setMosPwmDuty(targetDuty);
        } else {
            int startDuty = targetDuty < 50 ? targetDuty : 50;
            setMosPwmDuty(startDuty);
        }
    } else if (!state) {
        mosDesiredOn = false;
        setMosPwmDuty(0);
    }
}

static void rescanI2C() {
    Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
    String found = "";
    for (uint8_t addr = 0x03; addr <= 0x77; addr++) {
        Wire.beginTransmission(addr);
        if (Wire.endTransmission() == 0) {
            if (found.length() > 0) found += ", ";
            char buf[8];
            snprintf(buf, sizeof(buf), "0x%02X", addr);
            found += buf;
        }
    }
    i2cList = found.length() > 0 ? found : "brak";

    bmpOk = false;
    bmpAddr = 0;
    if (bmp.begin(0x76)) {
        bmpOk = true;
        bmpAddr = 0x76;
    } else if (bmp.begin(0x77)) {
        bmpOk = true;
        bmpAddr = 0x77;
    }

    if (bmpOk) {
        bmp.setSampling(
            Adafruit_BMP280::MODE_NORMAL,
            Adafruit_BMP280::SAMPLING_X2,
            Adafruit_BMP280::SAMPLING_X16,
            Adafruit_BMP280::FILTER_X16,
            Adafruit_BMP280::STANDBY_MS_500
        );
        bmpTemp = bmp.readTemperature();
        bmpPres = bmp.readPressure() / 100.0f;
    } else {
        bmpTemp = NAN;
        bmpPres = NAN;
    }

    dht.begin();
}

static void readSoilNow() {
    long s1 = 0;
    long mv1 = 0;
    long s2 = 0;
    long mv2 = 0;
    for (int i = 0; i < 4; i++) {
        s1 += analogRead(PIN_SOIL_1);
        mv1 += analogReadMilliVolts(PIN_SOIL_1);
        s2 += analogRead(PIN_SOIL_2);
        mv2 += analogReadMilliVolts(PIN_SOIL_2);
    }
    soil1Raw = (int)(s1 / 4);
    soil1Mv = (int)(mv1 / 4);
    soil1Pct = adcToPercent(soil1Raw);
    soil2Raw = (int)(s2 / 4);
    soil2Mv = (int)(mv2 / 4);
    soil2Pct = adcToPercent(soil2Raw);
}

static void readDhtNow() {
    float h = dht.readHumidity();
    float t = dht.readTemperature();
    if (!isnan(h) && !isnan(t)) {
        dhtHum = h;
        dhtTemp = t;
        dhtOk = true;
    } else {
        dhtOk = false;
    }
}

static void updateButtonsAndWater() {
    unsigned long now = millis();
    bool r1 = (digitalRead(PIN_BUTTON) == LOW);
    if (r1 != sw1RawPrev) {
        sw1RawPrev = r1;
        sw1LastChangeMs = now;
    } else if ((now - sw1LastChangeMs) >= 20 && r1 != sw1Pressed) {
        sw1Pressed = r1;
        if (sw1Pressed) {
            sw1Count++;
            Serial.printf("[PCB-TEST] SW1 (GPIO3) klik! (#%lu)\n", (unsigned long)sw1Count);
        }
    }

    bool r2 = (digitalRead(PIN_SW2) == LOW);
    if (r2 != sw2RawPrev) {
        sw2RawPrev = r2;
        sw2LastChangeMs = now;
    } else if ((now - sw2LastChangeMs) >= 20 && r2 != sw2Pressed) {
        sw2Pressed = r2;
        if (sw2Pressed) {
            sw2Count++;
            Serial.printf("[PCB-TEST] SW2 (GPIO4) klik! (#%lu)\n", (unsigned long)sw2Count);
        }
    }

    waterLow = (digitalRead(PIN_WATER_LEVEL) == LOW);
}

static void updateOutputs() {
    unsigned long now = millis();
    if (ledMode == MODE_OFF) {
        if (ledState) applyLed(false);
    } else if (ledMode == MODE_ON) {
        if (!ledState) applyLed(true);
    } else if (ledMode == MODE_BLINK) {
        if (now - ledLastToggleMs >= ledPeriodMs) {
            ledLastToggleMs = now;
            applyLed(!ledState);
        }
    }

    if (mosMode == MODE_OFF) {
        if (mosDesiredOn) applyMos(false);
    } else if (mosMode == MODE_ON) {
        if (!mosDesiredOn) applyMos(true);
    } else if (mosMode == MODE_BLINK) {
        if (now - mosLastToggleMs >= mosPeriodMs) {
            mosLastToggleMs = now;
            applyMos(!mosDesiredOn);
        }
    } else if (mosMode == MODE_PULSE) {
        if (now - mosPulseStartMs >= 2000) {
            mosMode = MODE_OFF;
            applyMos(false);
        } else if (!mosDesiredOn) {
            applyMos(true);
        }
    }

    if (mosDesiredOn && (now - mosLastRampTickMs >= 15)) {
        mosLastRampTickMs = now;
        int targetDuty = (mosTargetPct * 255) / 100;
        if (mosRampMs == 0) {
            if (mosCurrentDuty != targetDuty) setMosPwmDuty(targetDuty);
        } else {
            unsigned long elapsed = now - mosOnStartMs;
            int startDuty = targetDuty < 50 ? targetDuty : 50;
            if (elapsed >= mosRampMs) {
                if (mosCurrentDuty != targetDuty) setMosPwmDuty(targetDuty);
            } else {
                int nextDuty = startDuty + (int)(((long)(targetDuty - startDuty) * (long)elapsed) / (long)mosRampMs);
                setMosPwmDuty(nextDuty);
            }
        }
    }
}

static const char INDEX_HTML[] PROGMEM = R"rawliteral(<!DOCTYPE html>
<html lang="pl">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>SWGT Plant Rev 1.0 - PCB Tester</title>
<style>
:root{--bg:#0d1117;--card:#161b22;--bd:#30363d;--tx:#e6edf3;--mut:#8b949e;--grn:#3fb950;--yel:#d29922;--org:#f0883e;--red:#f85149;--blu:#58a6ff;--cyn:#39c5cf}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--tx);font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;padding:16px}
.wrap{max-width:1280px;margin:0 auto;display:flex;flex-direction:column;gap:14px}
.top{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:14px 18px;display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between}
.title{display:flex;align-items:center;gap:10px;font-weight:700;font-size:1.15rem}
.dot{width:12px;height:12px;border-radius:50%;background:var(--grn);box-shadow:0 0 10px var(--grn)}
.dot.err{background:var(--red);box-shadow:0 0 10px var(--red)}
.meta{display:flex;flex-wrap:wrap;gap:10px;align-items:center;font-size:.88rem;color:var(--mut)}
.pill{background:#21262d;border:1px solid var(--bd);border-radius:999px;padding:4px 10px;color:var(--tx)}
.grid{display:grid;grid-template-columns:1.15fr 1fr;gap:14px}
@media(max-width:980px){.grid{grid-template-columns:1fr}}
.card{background:var(--card);border:1px solid var(--bd);border-radius:12px;padding:16px;display:flex;flex-direction:column;gap:12px}
.card h2{margin:0;font-size:1rem;color:var(--tx);display:flex;align-items:center;justify-content:space-between}
.sub{font-size:.82rem;color:var(--mut)}
.board-box{background:#090c10;border:1px solid var(--bd);border-radius:10px;padding:10px}
svg{width:100%;height:auto;display:block}
.row{display:grid;grid-template-columns:repeat(2,1fr);gap:12px}
@media(max-width:600px){.row{grid-template-columns:1fr}}
.btns{display:flex;flex-wrap:wrap;gap:8px}
button{background:#21262d;color:var(--tx);border:1px solid var(--bd);border-radius:8px;padding:8px 12px;font-weight:600;cursor:pointer;font-size:.86rem;transition:.12s}
button:hover{border-color:var(--blu);background:#292e36}
button.act{background:#1f6feb;border-color:#58a6ff;color:#fff}
button.act-y{background:#9e6a03;border-color:#d29922;color:#fff}
button.act-o{background:#bd561d;border-color:#f0883e;color:#fff}
button.act-r{background:#b62324;border-color:#f85149;color:#fff}
.sw-box{display:grid;grid-template-columns:1fr 1fr;gap:10px}
.sw-ind{border:2px solid var(--bd);border-radius:10px;padding:14px;text-align:center;transition:.08s;background:#0d1117}
.sw-ind.on{border-color:var(--grn);background:rgba(63,185,80,.18);box-shadow:0 0 18px rgba(63,185,80,.35)}
.sw-lbl{font-weight:700;font-size:1rem}
.sw-st{font-size:.85rem;margin-top:4px;color:var(--mut)}
.sw-ind.on .sw-st{color:var(--grn);font-weight:700}
.kv{display:flex;justify-content:space-between;align-items:center;padding:6px 0;border-bottom:1px solid #21262d;font-size:.9rem}
.kv:last-child{border-bottom:none}
.val{font-family:ui-monospace,Consolas,monospace;font-weight:700}
.bar{height:10px;background:#21262d;border-radius:999px;overflow:hidden;margin-top:4px}
.bar>div{height:100%;background:linear-gradient(90deg,var(--yel),var(--grn),var(--cyn));width:0%;transition:width .15s}
.badge{padding:3px 9px;border-radius:999px;font-size:.78rem;font-weight:700}
.b-ok{background:rgba(63,185,80,.2);color:var(--grn);border:1px solid rgba(63,185,80,.4)}
.b-warn{background:rgba(240,136,62,.2);color:var(--org);border:1px solid rgba(240,136,62,.4)}
.b-err{background:rgba(248,81,73,.2);color:var(--red);border:1px solid rgba(248,81,73,.4)}
.b-mut{background:#21262d;color:var(--mut);border:1px solid var(--bd)}
table{width:100%;border-collapse:collapse;font-size:.84rem}
th,td{padding:6px 8px;text-align:left;border-bottom:1px solid #21262d}
th{color:var(--mut);font-weight:600}
.pin-chip{display:inline-block;padding:2px 7px;border-radius:6px;font-family:ui-monospace,Consolas,monospace;font-size:.78rem;font-weight:700}
</style>
</head>
<body>
<div class="wrap">
  <div class="top">
    <div class="title"><span id="connDot" class="dot"></span><span>SWGT Plant Rev 1.0 - Live PCB Tester</span></div>
    <div class="meta">
      <span class="pill">AP: <b id="apIp">-</b></span>
      <span class="pill">WiFi: <b id="staIp">-</b></span>
      <span class="pill">Uptime: <b id="uptime">0s</b></span>
      <button onclick="post('/api/rescan')">Skanuj I2C / Czujniki</button>
      <button onclick="post('/api/reset_counts')">Zeruj liczniki</button>
    </div>
  </div>

  <div class="grid">
    <div class="card">
      <h2><span>Wizualizacja plytki PCB (kliknij D1 lub Q1)</span><span class="sub">Odswiezanie co 100 ms</span></h2>
      <div class="board-box">
        <svg viewBox="0 0 540 530" xmlns="http://www.w3.org/2000/svg">
          <rect x="20" y="15" width="500" height="500" rx="14" fill="#12151a" stroke="#484f58" stroke-width="2"/>
          <circle cx="46" cy="41" r="10" fill="#090c10" stroke="#8b949e" stroke-width="3"/>
          <circle cx="494" cy="41" r="10" fill="#090c10" stroke="#8b949e" stroke-width="3"/>
          <circle cx="46" cy="489" r="10" fill="#090c10" stroke="#8b949e" stroke-width="3"/>
          <circle cx="494" cy="489" r="10" fill="#090c10" stroke="#8b949e" stroke-width="3"/>

          <rect x="45" y="45" width="170" height="130" rx="8" fill="none" stroke="#30363d" stroke-width="1.5"/>
          <text x="130" y="88" text-anchor="middle" fill="#e6edf3" font-size="13" font-weight="700">SWGT PLANT REV 1.0</text>
          <text x="130" y="110" text-anchor="middle" fill="#8b949e" font-size="11">LIVE HARDWARE TESTER</text>
          <rect x="75" y="122" width="110" height="36" rx="6" fill="#161b22" stroke="#30363d"/>
          <text x="130" y="144" text-anchor="middle" fill="#3fb950" font-size="11" font-weight="700">ESP32-C3 SUPERMINI</text>

          <g id="svgP2">
            <rect x="365" y="34" width="112" height="44" rx="6" fill="#1c2128" stroke="#58a6ff" stroke-width="1.5"/>
            <text x="421" y="53" text-anchor="middle" fill="#e6edf3" font-size="11" font-weight="700">P2: BMP280</text>
            <text id="svgP2Txt" x="421" y="69" text-anchor="middle" fill="#8b949e" font-size="10">I2C 8/9</text>
          </g>

          <g id="svgJ2">
            <rect x="26" y="195" width="76" height="58" rx="6" fill="#0d419d" stroke="#58a6ff" stroke-width="1.5"/>
            <text x="64" y="216" text-anchor="middle" fill="#fff" font-size="11" font-weight="700">J2 SOIL 1</text>
            <text id="svgJ2Txt" x="64" y="236" text-anchor="middle" fill="#c9d1d9" font-size="10">GPIO0: -</text>
          </g>

          <g id="svgJ3">
            <rect x="26" y="268" width="76" height="58" rx="6" fill="#0d419d" stroke="#58a6ff" stroke-width="1.5"/>
            <text x="64" y="289" text-anchor="middle" fill="#fff" font-size="11" font-weight="700">J3 SOIL 2</text>
            <text id="svgJ3Txt" x="64" y="309" text-anchor="middle" fill="#c9d1d9" font-size="10">GPIO1: -</text>
          </g>

          <g id="svgP8">
            <rect x="26" y="342" width="76" height="48" rx="6" fill="#1c2128" stroke="#39c5cf" stroke-width="1.5"/>
            <text x="64" y="362" text-anchor="middle" fill="#e6edf3" font-size="11" font-weight="700">P8 DHT11</text>
            <text id="svgP8Txt" x="64" y="378" text-anchor="middle" fill="#8b949e" font-size="10">GPIO2: -</text>
          </g>

          <g id="svgSW1">
            <rect id="svgSW1Bg" x="58" y="422" width="66" height="66" rx="8" fill="#21262d" stroke="#8b949e" stroke-width="2"/>
            <circle id="svgSW1Cap" cx="91" cy="455" r="18" fill="#30363d" stroke="#8b949e" stroke-width="1.5"/>
            <text x="91" y="415" text-anchor="middle" fill="#e6edf3" font-size="10" font-weight="700">SW1 (GPIO3)</text>
            <text x="91" y="502" text-anchor="middle" fill="#8b949e" font-size="9">PAIR/RST</text>
          </g>

          <g id="svgSW2">
            <rect id="svgSW2Bg" x="142" y="422" width="66" height="66" rx="8" fill="#21262d" stroke="#8b949e" stroke-width="2"/>
            <circle id="svgSW2Cap" cx="175" cy="455" r="18" fill="#30363d" stroke="#8b949e" stroke-width="1.5"/>
            <text x="175" y="415" text-anchor="middle" fill="#e6edf3" font-size="10" font-weight="700">SW2 (GPIO4)</text>
            <text x="175" y="502" text-anchor="middle" fill="#8b949e" font-size="9">WAKE/WATER</text>
          </g>

          <g id="svgU1">
            <rect x="200" y="165" width="145" height="175" rx="8" fill="#1b1f24" stroke="#d29922" stroke-width="2"/>
            <rect x="242" y="294" width="60" height="44" rx="4" fill="#6e7681"/>
            <text x="272" y="320" text-anchor="middle" fill="#0d1117" font-size="10" font-weight="700">USB-C</text>
            <text x="272" y="235" text-anchor="middle" fill="#e6edf3" font-size="12" font-weight="700">U1</text>
            <text x="272" y="252" text-anchor="middle" fill="#8b949e" font-size="10">ESP32-C3</text>

            <rect x="190" y="182" width="12" height="11" rx="2" fill="#d29922"/><text x="206" y="191" fill="#c9d1d9" font-size="8">5V</text>
            <rect x="190" y="200" width="12" height="11" rx="2" fill="#484f58"/><text x="206" y="209" fill="#c9d1d9" font-size="8">GND</text>
            <rect x="190" y="218" width="12" height="11" rx="2" fill="#d29922"/><text x="206" y="227" fill="#c9d1d9" font-size="8">3V3</text>
            <rect id="pinG4" x="190" y="236" width="12" height="11" rx="2" fill="#484f58"/><text x="206" y="245" fill="#c9d1d9" font-size="8">G4 SW2</text>
            <rect id="pinG3" x="190" y="254" width="12" height="11" rx="2" fill="#484f58"/><text x="206" y="263" fill="#c9d1d9" font-size="8">G3 SW1</text>
            <rect id="pinG2" x="190" y="272" width="12" height="11" rx="2" fill="#39c5cf"/><text x="206" y="281" fill="#c9d1d9" font-size="8">G2 DHT</text>
            <rect id="pinG1" x="190" y="290" width="12" height="11" rx="2" fill="#58a6ff"/><text x="206" y="299" fill="#c9d1d9" font-size="8">G1 S2</text>
            <rect id="pinG0" x="190" y="308" width="12" height="11" rx="2" fill="#58a6ff"/><text x="206" y="317" fill="#c9d1d9" font-size="8">G0 S1</text>

            <rect id="pinG5" x="342" y="182" width="12" height="11" rx="2" fill="#484f58"/><text x="339" y="191" text-anchor="end" fill="#c9d1d9" font-size="8">G5 MOS</text>
            <rect x="342" y="200" width="12" height="11" rx="2" fill="#21262d"/><text x="339" y="209" text-anchor="end" fill="#6e7681" font-size="8">G6 NC</text>
            <rect id="pinG7" x="342" y="218" width="12" height="11" rx="2" fill="#484f58"/><text x="339" y="227" text-anchor="end" fill="#c9d1d9" font-size="8">G7 WTR</text>
            <rect id="pinG8" x="342" y="236" width="12" height="11" rx="2" fill="#58a6ff"/><text x="339" y="245" text-anchor="end" fill="#c9d1d9" font-size="8">G8 SDA</text>
            <rect id="pinG9" x="342" y="254" width="12" height="11" rx="2" fill="#58a6ff"/><text x="339" y="263" text-anchor="end" fill="#c9d1d9" font-size="8">G9 SCL</text>
            <rect id="pinG10" x="342" y="272" width="12" height="11" rx="2" fill="#484f58"/><text x="339" y="281" text-anchor="end" fill="#c9d1d9" font-size="8">G10 LED</text>
            <rect x="342" y="290" width="12" height="11" rx="2" fill="#21262d"/><text x="339" y="299" text-anchor="end" fill="#6e7681" font-size="8">G20 NC</text>
            <rect x="342" y="308" width="12" height="11" rx="2" fill="#21262d"/><text x="339" y="317" text-anchor="end" fill="#6e7681" font-size="8">G21 NC</text>
          </g>

          <g id="svgD1" style="cursor:pointer" onclick="toggleLed()">
            <circle id="svgD1Glow" cx="410" cy="182" r="24" fill="rgba(210,153,34,0)"/>
            <circle id="svgD1Led" cx="410" cy="182" r="14" fill="#3b2f0b" stroke="#d29922" stroke-width="2"/>
            <text x="410" y="210" text-anchor="middle" fill="#e6edf3" font-size="10" font-weight="700">D1 LED (GPIO10)</text>
          </g>

          <g id="svgJ4">
            <rect id="svgJ4Bg" x="438" y="226" width="76" height="54" rx="6" fill="#0d419d" stroke="#58a6ff" stroke-width="1.5"/>
            <text x="476" y="246" text-anchor="middle" fill="#fff" font-size="10" font-weight="700">J4 WODA</text>
            <text id="svgJ4Txt" x="476" y="264" text-anchor="middle" fill="#c9d1d9" font-size="10">GPIO7: -</text>
          </g>

          <g id="svgQ1" style="cursor:pointer" onclick="toggleMos()">
            <rect id="svgQ1Glow" x="398" y="304" width="116" height="80" rx="10" fill="rgba(240,136,62,0)"/>
            <rect id="svgQ1Bg" x="404" y="310" width="104" height="68" rx="8" fill="#1c2128" stroke="#484f58" stroke-width="2"/>
            <text x="456" y="331" text-anchor="middle" fill="#e6edf3" font-size="11" font-weight="700">Q1 IRL540N</text>
            <text x="456" y="348" text-anchor="middle" fill="#8b949e" font-size="10">GPIO5 + D2</text>
            <text id="svgQ1Txt" x="456" y="366" text-anchor="middle" fill="#8b949e" font-size="11" font-weight="700">GATE LOW</text>
          </g>

          <g id="svgJ1">
            <rect id="svgJ1Bg" x="438" y="405" width="76" height="54" rx="6" fill="#0d419d" stroke="#58a6ff" stroke-width="1.5"/>
            <text x="476" y="426" text-anchor="middle" fill="#fff" font-size="10" font-weight="700">J1 POMPA</text>
            <text id="svgJ1Txt" x="476" y="444" text-anchor="middle" fill="#c9d1d9" font-size="10">OFF</text>
          </g>

          <rect x="260" y="438" width="90" height="48" rx="6" fill="#1c2128" stroke="#484f58"/>
          <text x="305" y="460" text-anchor="middle" fill="#e6edf3" font-size="10" font-weight="700">P1 USB-C</text>
          <text x="305" y="476" text-anchor="middle" fill="#8b949e" font-size="9">5V + R1/R2</text>

          <circle cx="386" cy="458" r="18" fill="#1c2128" stroke="#484f58"/>
          <text x="386" y="462" text-anchor="middle" fill="#8b949e" font-size="9">C3</text>
        </svg>
      </div>
    </div>

    <div style="display:flex;flex-direction:column;gap:14px">
      <div class="row">
        <div class="card">
          <h2><span>LED D1 (GPIO 10)</span><span id="ledBadge" class="badge b-mut">OFF</span></h2>
          <div class="btns">
            <button id="ledOff" onclick="setLed('off',500)">OFF</button>
            <button id="ledOn" onclick="setLed('on',500)">ON</button>
            <button id="ledBlink2" onclick="setLed('blink',200)">BLINK 200ms</button>
            <button id="ledBlink5" onclick="setLed('blink',500)">BLINK 500ms</button>
            <button id="ledBlink10" onclick="setLed('blink',1000)">BLINK 1s</button>
          </div>
        </div>

        <div class="card">
          <h2><span>MOSFET Q1 / J1 (GPIO 5)</span><span id="mosBadge" class="badge b-mut">LOW 0%</span></h2>
          <div class="btns">
            <button id="mosOff" onclick="setMos('off',2000)">OFF</button>
            <button id="mosOn" onclick="setMos('on',2000)">SOFT ON</button>
            <button id="mosBlink" onclick="setMos('blink',2000)">SOFT BLINK 2s</button>
            <button id="mosPulse" onclick="setMos('pulse',2000)">SOFT IMPULS 2s</button>
          </div>
          <div class="kv"><span>Limit mocy PWM (<b id="mosPctLbl">100</b>%)</span>
            <div class="btns">
              <button id="pct60" onclick="setMosPct(60)">60%</button>
              <button id="pct75" onclick="setMosPct(75)">75%</button>
              <button id="pct85" onclick="setMosPct(85)">85%</button>
              <button id="pct100" onclick="setMosPct(100)">100%</button>
            </div>
          </div>
          <input id="mosSlider" type="range" min="20" max="100" step="5" value="100" onchange="setMosPct(this.value)">
          <div class="kv"><span>Czas Soft-Start</span>
            <div class="btns">
              <button id="rmp0" onclick="setMosRamp(0)">0ms (Hard)</button>
              <button id="rmp400" onclick="setMosRamp(400)">400ms</button>
              <button id="rmp600" onclick="setMosRamp(600)">600ms</button>
              <button id="rmp1000" onclick="setMosRamp(1000)">1000ms</button>
            </div>
          </div>
        </div>
      </div>

      <div class="card">
        <h2><span>Przyciski fizyczne (SW1 / SW2)</span><span class="sub">Wcisnij na plytce aby sprawdzic</span></h2>
        <div class="sw-box">
          <div id="sw1Card" class="sw-ind">
            <div class="sw-lbl">SW1 - PAIR / RST (GPIO 3)</div>
            <div id="sw1State" class="sw-st">Puszczony · klikniec: 0</div>
          </div>
          <div id="sw2Card" class="sw-ind">
            <div class="sw-lbl">SW2 - WAKE / WATER (GPIO 4)</div>
            <div id="sw2State" class="sw-st">Puszczony · klikniec: 0</div>
          </div>
        </div>
      </div>

      <div class="row">
        <div class="card">
          <h2><span>BMP280 (P2 · I2C 8/9)</span><span id="bmpBadge" class="badge b-mut">-</span></h2>
          <div class="kv"><span>Wykryte I2C</span><span id="i2cList" class="val">-</span></div>
          <div class="kv"><span>Temperatura</span><span id="bmpTemp" class="val">-</span></div>
          <div class="kv"><span>Cisnienie</span><span id="bmpPres" class="val">-</span></div>
        </div>

        <div class="card">
          <h2><span>DHT11 (P8 · GPIO 2)</span><span id="dhtBadge" class="badge b-mut">-</span></h2>
          <div class="kv"><span>Wilgotnosc pow.</span><span id="dhtHum" class="val">-</span></div>
          <div class="kv"><span>Temperatura</span><span id="dhtTemp" class="val">-</span></div>
        </div>
      </div>

      <div class="card">
        <h2><span>Gleba (J2 / J3) i Poziom wody (J4)</span><span id="wtrBadge" class="badge b-mut">-</span></h2>
        <div>
          <div class="kv"><span>J2 SOIL_1 (GPIO 0)</span><span id="s1Txt" class="val">-</span></div>
          <div class="bar"><div id="s1Bar"></div></div>
        </div>
        <div>
          <div class="kv"><span>J3 SOIL_2 (GPIO 1)</span><span id="s2Txt" class="val">-</span></div>
          <div class="bar"><div id="s2Bar"></div></div>
        </div>
        <div class="kv"><span>J4 WATER_LVL (GPIO 7)</span><span id="wtrTxt" class="val">-</span></div>
      </div>
    </div>
  </div>

  <div class="card">
    <h2><span>Stan wszystkich pinow ESP32-C3 (U1)</span><span class="sub">Na zywo</span></h2>
    <table>
      <thead><tr><th>Pin U1</th><th>Siec PCB</th><th>Rola</th><th>Stan na zywo</th></tr></thead>
      <tbody id="pinTbl"></tbody>
    </table>
  </div>
</div>

<script>
let lastState = null;

async function post(url){
  try{ await fetch(url,{method:'POST'}); }catch(e){}
}
function setLed(mode, period){
  post('/api/led?mode='+mode+'&period='+period);
}
function setMos(mode, period){
  post('/api/mos?mode='+mode+'&period='+period);
}
function setMosPct(pct){
  post('/api/mos?pct='+pct);
}
function setMosRamp(ramp){
  post('/api/mos?ramp='+ramp);
}
function toggleLed(){
  if(!lastState) return;
  if(lastState.ledMode === 'on') setLed('off', 500);
  else setLed('on', 500);
}
function toggleMos(){
  if(!lastState) return;
  if(lastState.mosMode === 'on' || lastState.mosMode === 'blink') setMos('off', 2000);
  else setMos('blink', 2000);
}

function setBtn(id, active, cls){
  const el = document.getElementById(id);
  el.className = active ? cls : '';
}

async function poll(){
  const dot = document.getElementById('connDot');
  try{
    const r = await fetch('/api/state', {cache:'no-store'});
    const d = await r.json();
    lastState = d;
    dot.className = 'dot';

    document.getElementById('apIp').textContent = d.apIp + ' (SWGT-TEST)';
    document.getElementById('staIp').textContent = d.staConnected ? d.staIp : 'brak';
    document.getElementById('uptime').textContent = Math.floor(d.uptimeMs/1000) + 's';

    const lb = document.getElementById('ledBadge');
    lb.textContent = d.ledOn ? 'HIGH ('+d.ledMode.toUpperCase()+')' : 'LOW ('+d.ledMode.toUpperCase()+')';
    lb.className = 'badge ' + (d.ledOn ? 'b-warn' : 'b-mut');
    setBtn('ledOff', d.ledMode==='off', 'act');
    setBtn('ledOn', d.ledMode==='on', 'act-y');
    setBtn('ledBlink2', d.ledMode==='blink' && d.ledPeriodMs===200, 'act-y');
    setBtn('ledBlink5', d.ledMode==='blink' && d.ledPeriodMs===500, 'act-y');
    setBtn('ledBlink10', d.ledMode==='blink' && d.ledPeriodMs===1000, 'act-y');

    const mb = document.getElementById('mosBadge');
    mb.textContent = d.mosOn ? ('PWM '+d.mosPct+'% ('+d.mosDuty+'/255)') : ('LOW 0% ('+d.mosMode.toUpperCase()+')');
    mb.className = 'badge ' + (d.mosOn ? 'b-err' : 'b-mut');
    setBtn('mosOff', d.mosMode==='off', 'act');
    setBtn('mosOn', d.mosMode==='on', 'act-r');
    setBtn('mosBlink', d.mosMode==='blink', 'act-o');
    setBtn('mosPulse', d.mosMode==='pulse', 'act-r');
    document.getElementById('mosPctLbl').textContent = d.mosTargetPct;
    const sl = document.getElementById('mosSlider');
    if (document.activeElement !== sl) sl.value = d.mosTargetPct;
    setBtn('pct60', d.mosTargetPct===60, 'act-o');
    setBtn('pct75', d.mosTargetPct===75, 'act-o');
    setBtn('pct85', d.mosTargetPct===85, 'act-o');
    setBtn('pct100', d.mosTargetPct===100, 'act-o');
    setBtn('rmp0', d.mosRampMs===0, 'act-r');
    setBtn('rmp400', d.mosRampMs===400, 'act');
    setBtn('rmp600', d.mosRampMs===600, 'act');
    setBtn('rmp1000', d.mosRampMs===1000, 'act');

    document.getElementById('svgD1Led').setAttribute('fill', d.ledOn ? '#ffd33d' : '#3b2f0b');
    document.getElementById('svgD1Glow').setAttribute('fill', d.ledOn ? 'rgba(255,211,61,0.38)' : 'rgba(210,153,34,0)');
    document.getElementById('pinG10').setAttribute('fill', d.ledOn ? '#ffd33d' : '#484f58');

    document.getElementById('svgQ1Bg').setAttribute('stroke', d.mosOn ? '#f0883e' : '#484f58');
    document.getElementById('svgQ1Glow').setAttribute('fill', d.mosOn ? 'rgba(240,136,62,0.32)' : 'rgba(240,136,62,0)');
    document.getElementById('svgQ1Txt').textContent = d.mosOn ? ('PWM '+d.mosPct+'%') : 'GATE LOW';
    document.getElementById('svgQ1Txt').setAttribute('fill', d.mosOn ? '#f0883e' : '#8b949e');
    document.getElementById('svgJ1Bg').setAttribute('stroke', d.mosOn ? '#f85149' : '#58a6ff');
    document.getElementById('svgJ1Txt').textContent = d.mosOn ? (d.mosPct+'% PWM') : 'OFF';
    document.getElementById('pinG5').setAttribute('fill', d.mosOn ? '#f85149' : '#484f58');

    document.getElementById('sw1Card').className = 'sw-ind' + (d.sw1 ? ' on' : '');
    document.getElementById('sw1State').textContent = (d.sw1 ? 'WCISNIETY! ' : 'Puszczony ') + '· klikniec: ' + d.sw1Count;
    document.getElementById('sw2Card').className = 'sw-ind' + (d.sw2 ? ' on' : '');
    document.getElementById('sw2State').textContent = (d.sw2 ? 'WCISNIETY! ' : 'Puszczony ') + '· klikniec: ' + d.sw2Count;

    document.getElementById('svgSW1Bg').setAttribute('stroke', d.sw1 ? '#3fb950' : '#8b949e');
    document.getElementById('svgSW1Cap').setAttribute('fill', d.sw1 ? '#3fb950' : '#30363d');
    document.getElementById('pinG3').setAttribute('fill', d.sw1 ? '#3fb950' : '#484f58');

    document.getElementById('svgSW2Bg').setAttribute('stroke', d.sw2 ? '#3fb950' : '#8b949e');
    document.getElementById('svgSW2Cap').setAttribute('fill', d.sw2 ? '#3fb950' : '#30363d');
    document.getElementById('pinG4').setAttribute('fill', d.sw2 ? '#3fb950' : '#484f58');

    const bb = document.getElementById('bmpBadge');
    bb.textContent = d.bmpOk ? 'OK ('+d.bmpAddr+')' : 'BRAK';
    bb.className = 'badge ' + (d.bmpOk ? 'b-ok' : 'b-err');
    document.getElementById('i2cList').textContent = d.i2cList;
    document.getElementById('bmpTemp').textContent = d.bmpOk ? d.bmpTemp.toFixed(2)+' °C' : '-';
    document.getElementById('bmpPres').textContent = d.bmpOk ? d.bmpPres.toFixed(2)+' hPa' : '-';
    document.getElementById('svgP2Txt').textContent = d.bmpOk ? (d.bmpTemp.toFixed(1)+'°C '+d.bmpPres.toFixed(0)+'hPa') : 'BRAK I2C';
    document.getElementById('pinG8').setAttribute('fill', d.bmpOk ? '#3fb950' : '#f85149');
    document.getElementById('pinG9').setAttribute('fill', d.bmpOk ? '#3fb950' : '#f85149');

    const db = document.getElementById('dhtBadge');
    db.textContent = d.dhtOk ? 'OK' : 'BRAK';
    db.className = 'badge ' + (d.dhtOk ? 'b-ok' : 'b-err');
    document.getElementById('dhtHum').textContent = d.dhtOk ? d.dhtHum.toFixed(1)+' %' : '-';
    document.getElementById('dhtTemp').textContent = d.dhtOk ? d.dhtTemp.toFixed(1)+' °C' : '-';
    document.getElementById('svgP8Txt').textContent = d.dhtOk ? (d.dhtHum.toFixed(0)+'% '+d.dhtTemp.toFixed(1)+'°C') : 'BRAK DHT';
    document.getElementById('pinG2').setAttribute('fill', d.dhtOk ? '#3fb950' : '#f85149');

    document.getElementById('s1Txt').textContent = d.soil1Pct.toFixed(0)+'% · '+d.soil1Mv+' mV (ADC '+d.soil1Raw+')';
    document.getElementById('s1Bar').style.width = d.soil1Pct.toFixed(1)+'%';
    document.getElementById('svgJ2Txt').textContent = d.soil1Mv+'mV ('+d.soil1Pct.toFixed(0)+'%)';

    document.getElementById('s2Txt').textContent = d.soil2Pct.toFixed(0)+'% · '+d.soil2Mv+' mV (ADC '+d.soil2Raw+')';
    document.getElementById('s2Bar').style.width = d.soil2Pct.toFixed(1)+'%';
    document.getElementById('svgJ3Txt').textContent = d.soil2Mv+'mV ('+d.soil2Pct.toFixed(0)+'%)';

    const wb = document.getElementById('wtrBadge');
    const waterOk = !d.waterLow;
    wb.textContent = waterOk ? 'WODA OK (HIGH / OTWARTY)' : 'BRAK WODY (LOW / ZWARTY)';
    wb.className = 'badge ' + (waterOk ? 'b-ok' : 'b-err');
    document.getElementById('wtrTxt').textContent = waterOk ? 'Stan HIGH (pull-up · Woda OK)' : 'Stan LOW (zwarcie do GND · Brak wody)';
    document.getElementById('svgJ4Txt').textContent = waterOk ? 'HIGH (OK)' : 'LOW (BRAK)';
    document.getElementById('pinG7').setAttribute('fill', waterOk ? '#3fb950' : '#f85149');

    const rows = [
      ['GPIO 0','SOIL_1 (J2)','Wejscie ADC 1', d.soil1Raw+' ADC / '+d.soil1Mv+' mV ('+d.soil1Pct.toFixed(0)+'%)'],
      ['GPIO 1','SOIL_2 (J3)','Wejscie ADC 2', d.soil2Raw+' ADC / '+d.soil2Mv+' mV ('+d.soil2Pct.toFixed(0)+'%)'],
      ['GPIO 2','DHT_DATA (P8)','Czujnik DHT11', d.dhtOk ? (d.dhtHum.toFixed(1)+'% / '+d.dhtTemp.toFixed(1)+'°C') : 'Brak odczytu'],
      ['GPIO 3','SW1 (PAIR/RST)','Przycisk 1', d.sw1 ? 'LOW - WCISNIETY ('+d.sw1Count+')' : 'HIGH - puszczony ('+d.sw1Count+')'],
      ['GPIO 4','SW2 (WAKE/WATER)','Przycisk 2', d.sw2 ? 'LOW - WCISNIETY ('+d.sw2Count+')' : 'HIGH - puszczony ('+d.sw2Count+')'],
      ['GPIO 5','MOSFET Q1 (J1)','Wyjscie pompki', d.mosOn ? ('PWM '+d.mosPct+'% ('+d.mosMode+')') : 'LOW 0V ('+d.mosMode+')'],
      ['GPIO 6','NC','Niepodlaczony', '-'],
      ['GPIO 7','WATER_LVL (J4)','Czujnik poziomu', d.waterLow ? 'LOW - BRAK WODY (zwarcie do GND)' : 'HIGH - WODA OK (pull-up)'],
      ['GPIO 8','I2C_SDA (P2)','Magistrala I2C', d.bmpOk ? 'BMP280 OK ('+d.bmpAddr+')' : 'Skan: '+d.i2cList],
      ['GPIO 9','I2C_SCL (P2)','Magistrala I2C', d.bmpOk ? d.bmpTemp.toFixed(2)+'°C / '+d.bmpPres.toFixed(1)+' hPa' : 'Brak BMP280'],
      ['GPIO 10','LED_STATUS (D1)','Zolta dioda LED', d.ledOn ? 'HIGH 3.3V ('+d.ledMode+')' : 'LOW 0V ('+d.ledMode+')'],
      ['GPIO 20 / 21','NC','Niepodlaczone', '-']
    ];
    document.getElementById('pinTbl').innerHTML = rows.map(r =>
      '<tr><td><b>'+r[0]+'</b></td><td>'+r[1]+'</td><td>'+r[2]+'</td><td><span class="pin-chip">'+r[3]+'</span></td></tr>'
    ).join('');
  }catch(e){
    dot.className = 'dot err';
  }
}
poll();
setInterval(poll, 100);
</script>
</body>
</html>)rawliteral";

static void handleRoot() {
    server.send_P(200, "text/html; charset=utf-8", INDEX_HTML);
}

static void handleState() {
    char addrBuf[8];
    if (bmpAddr > 0) snprintf(addrBuf, sizeof(addrBuf), "0x%02X", bmpAddr);
    else snprintf(addrBuf, sizeof(addrBuf), "brak");

    bool staConn = (WiFi.status() == WL_CONNECTED);
    String staIp = staConn ? WiFi.localIP().toString() : "brak";

    String json = "{";
    json += "\"uptimeMs\":" + String(millis()) + ",";
    json += "\"apIp\":\"" + WiFi.softAPIP().toString() + "\",";
    json += "\"staConnected\":" + String(staConn ? "true" : "false") + ",";
    json += "\"staIp\":\"" + staIp + "\",";
    json += "\"ledMode\":\"" + String(modeName(ledMode)) + "\",";
    json += "\"ledOn\":" + String(ledState ? "true" : "false") + ",";
    json += "\"ledPeriodMs\":" + String(ledPeriodMs) + ",";
    json += "\"mosMode\":\"" + String(modeName(mosMode)) + "\",";
    json += "\"mosOn\":" + String(mosCurrentDuty > 0 ? "true" : "false") + ",";
    json += "\"mosDuty\":" + String(mosCurrentDuty) + ",";
    json += "\"mosPct\":" + String((mosCurrentDuty * 100) / 255) + ",";
    json += "\"mosTargetPct\":" + String(mosTargetPct) + ",";
    json += "\"mosRampMs\":" + String(mosRampMs) + ",";
    json += "\"mosPeriodMs\":" + String(mosPeriodMs) + ",";
    json += "\"sw1\":" + String(sw1Pressed ? "true" : "false") + ",";
    json += "\"sw1Count\":" + String(sw1Count) + ",";
    json += "\"sw2\":" + String(sw2Pressed ? "true" : "false") + ",";
    json += "\"sw2Count\":" + String(sw2Count) + ",";
    json += "\"waterLow\":" + String(waterLow ? "true" : "false") + ",";
    json += "\"soil1Raw\":" + String(soil1Raw) + ",";
    json += "\"soil1Mv\":" + String(soil1Mv) + ",";
    json += "\"soil1Pct\":" + String(soil1Pct, 1) + ",";
    json += "\"soil2Raw\":" + String(soil2Raw) + ",";
    json += "\"soil2Mv\":" + String(soil2Mv) + ",";
    json += "\"soil2Pct\":" + String(soil2Pct, 1) + ",";
    json += "\"bmpOk\":" + String(bmpOk ? "true" : "false") + ",";
    json += "\"bmpAddr\":\"" + String(addrBuf) + "\",";
    json += "\"bmpTemp\":" + String(isnan(bmpTemp) ? 0.0f : bmpTemp, 2) + ",";
    json += "\"bmpPres\":" + String(isnan(bmpPres) ? 0.0f : bmpPres, 2) + ",";
    json += "\"i2cList\":\"" + i2cList + "\",";
    json += "\"dhtOk\":" + String(dhtOk ? "true" : "false") + ",";
    json += "\"dhtHum\":" + String(isnan(dhtHum) ? 0.0f : dhtHum, 1) + ",";
    json += "\"dhtTemp\":" + String(isnan(dhtTemp) ? 0.0f : dhtTemp, 1);
    json += "}";

    server.sendHeader("Cache-Control", "no-store");
    server.send(200, "application/json", json);
}

static void handleLed() {
    String mode = server.arg("mode");
    long p = server.arg("period").toInt();
    if (p >= 50 && p <= 10000) ledPeriodMs = (unsigned long)p;

    if (mode == "on") {
        ledMode = MODE_ON;
        applyLed(true);
    } else if (mode == "blink") {
        ledMode = MODE_BLINK;
        ledLastToggleMs = millis();
    } else {
        ledMode = MODE_OFF;
        applyLed(false);
    }
    server.send(200, "application/json", "{\"ok\":true}");
}

static void handleMos() {
    if (server.hasArg("period")) {
        long p = server.arg("period").toInt();
        if (p >= 200 && p <= 10000) mosPeriodMs = (unsigned long)p;
    }
    if (server.hasArg("pct")) {
        int pct = server.arg("pct").toInt();
        if (pct >= 10 && pct <= 100) mosTargetPct = pct;
    }
    if (server.hasArg("ramp")) {
        long r = server.arg("ramp").toInt();
        if (r >= 0 && r <= 3000) mosRampMs = (unsigned long)r;
    }
    if (server.hasArg("mode")) {
        String mode = server.arg("mode");
        if (mode == "on") {
            mosMode = MODE_ON;
            applyMos(true);
        } else if (mode == "blink") {
            mosMode = MODE_BLINK;
            mosLastToggleMs = millis();
            applyMos(true);
        } else if (mode == "pulse") {
            mosMode = MODE_PULSE;
            mosPulseStartMs = millis();
            applyMos(true);
        } else {
            mosMode = MODE_OFF;
            applyMos(false);
        }
    }
    server.send(200, "application/json", "{\"ok\":true}");
}

static void handleRescan() {
    rescanI2C();
    readDhtNow();
    readSoilNow();
    server.send(200, "application/json", "{\"ok\":true}");
}

static void handleResetCounts() {
    sw1Count = 0;
    sw2Count = 0;
    server.send(200, "application/json", "{\"ok\":true}");
}

void setup() {
    Serial.begin(115200);
    delay(800);
    Serial.println("\n=== SWGT PLANT REV 1.0 - PCB HARDWARE TESTER ===");

    pinMode(PIN_LED_STATUS, OUTPUT);
    applyLed(true);

    ledcSetup(0, 1000, 8);
    ledcAttachPin(PIN_PUMP, 0);
    setMosPwmDuty(0);

    pinMode(PIN_BUTTON, INPUT_PULLUP);
    pinMode(PIN_SW2, INPUT_PULLUP);
    pinMode(PIN_WATER_LEVEL, INPUT_PULLUP);

    analogReadResolution(12);
    pinMode(PIN_SOIL_1, INPUT);
    pinMode(PIN_SOIL_2, INPUT);

    rescanI2C();
    readSoilNow();
    readDhtNow();

    Serial.printf("I2C skan: %s | BMP280: %s | DHT11: %s\n",
                  i2cList.c_str(),
                  bmpOk ? "OK" : "BRAK",
                  dhtOk ? "OK" : "BRAK");

    WiFi.mode(WIFI_AP_STA);
    WiFi.setTxPower(WIFI_POWER_8_5dBm);
    WiFi.softAP("SWGT-TEST", "12345678");
    Serial.printf("WiFi AP: SSID=SWGT-TEST, PASS=12345678, IP=%s\n", WiFi.softAPIP().toString().c_str());

    String ssid = "";
    String pass = "";
#if defined(TEST_WIFI_SSID) && defined(TEST_WIFI_PASS)
    ssid = TEST_WIFI_SSID;
    pass = TEST_WIFI_PASS;
#else
    Preferences prefs;
    if (prefs.begin("swgt_wifi", true)) {
        ssid = prefs.getString("ssid", "");
        pass = prefs.getString("pass", "");
        prefs.end();
    }
#endif
    if (ssid.length() > 0) {
        Serial.printf("WiFi STA: laczenie z %s...\n", ssid.c_str());
        WiFi.begin(ssid.c_str(), pass.c_str());
        unsigned long t0 = millis();
        while (WiFi.status() != WL_CONNECTED && millis() - t0 < 10000) {
            delay(250);
            Serial.print(".");
        }
        Serial.println();
        if (WiFi.status() == WL_CONNECTED) {
            staWasConnected = true;
            Serial.printf("WiFi STA: http://%s/\n", WiFi.localIP().toString().c_str());
        } else {
            Serial.println("WiFi STA: nie polaczono w 10s (uzyj AP 192.168.4.1)");
        }
    }

    server.on("/", HTTP_GET, handleRoot);
    server.on("/api/state", HTTP_GET, handleState);
    server.on("/api/led", HTTP_ANY, handleLed);
    server.on("/api/mos", HTTP_ANY, handleMos);
    server.on("/api/rescan", HTTP_ANY, handleRescan);
    server.on("/api/reset_counts", HTTP_ANY, handleResetCounts);
    server.begin();
    Serial.println("HTTP server gotowy na porcie 80.");
}

void loop() {
    server.handleClient();
    updateButtonsAndWater();
    updateOutputs();

    unsigned long now = millis();
    if (now - lastSoilMs >= 100) {
        lastSoilMs = now;
        readSoilNow();
    }
    if (now - lastBmpMs >= 1000) {
        lastBmpMs = now;
        if (bmpOk) {
            bmpTemp = bmp.readTemperature();
            bmpPres = bmp.readPressure() / 100.0f;
        }
    }
    if (now - lastDhtMs >= 2500) {
        lastDhtMs = now;
        readDhtNow();
    }
    if (now - lastLogMs >= 5000) {
        lastLogMs = now;
        bool staNow = (WiFi.status() == WL_CONNECTED);
        if (staNow && !staWasConnected) {
            staWasConnected = true;
            Serial.printf("WiFi STA dolaczylo! Otworz http://%s/\n", WiFi.localIP().toString().c_str());
        }
        Serial.printf("[PCB-TEST] AP: http://%s/ | STA: %s | BMP:%s DHT:%s | SW1=%d SW2=%d | LED=%d MOS=%d\n",
                      WiFi.softAPIP().toString().c_str(),
                      staNow ? WiFi.localIP().toString().c_str() : "brak",
                      bmpOk ? "OK" : "NO",
                      dhtOk ? "OK" : "NO",
                      sw1Pressed ? 1 : 0,
                      sw2Pressed ? 1 : 0,
                      ledState ? 1 : 0,
                      mosCurrentDuty);
    }
}
