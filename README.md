# SWGT Smart Home — Rodzina urządzeń IoT (ESP32-C3 & ESP32-CAM)

Modułowy ekosystem urządzeń smart home oparty na wspólnym rdzeniu **SWGT Core** (`BLE provisioning`, skan Wi-Fi 2.4 GHz, trwałe ID `SWGT-XXXX` w NVS, telemetria FSM) oraz jednej wielourządzeniowej aplikacji **Flutter — SWGT Smart Home** (Android / Web).

### Urządzenia w rodzinie SWGT
1. **SWGT Plant (`plant_station`)** — autonomiczna stacja pogodowa i system nawadniania roślin na **ESP32-C3 SuperMini** + dwuwarstwowej płytce PCB (Altium Designer).
2. **SWGT Intercom (`intercom_cam`)** — smart domofon z kamerą na **AI-Thinker ESP32-CAM (OV2640)** z wybudzaniem sprzętowym z dzwonka, podglądem na żywo LAN MJPEG / Cloud, historią zdjęć i opcją podtrzymania wybudzenia.

---

## Sprzęt i prototypy

### SWGT Plant — PCB Rev 1.0 (86.5 × 85.5 mm · ESP32-C3)
| Zmontowana płytka | Widok 3D (Altium) |
| :---: | :---: |
| ![Zmontowana płytka PCB](docs/images/pcb_assembled.jpg) | ![Widok 3D PCB](docs/images/pcb_3d.jpg) |

| Projekt 2D PCB | Schemat ideowy |
| :---: | :---: |
| ![Layout 2D PCB](docs/images/pcb_layout_2d.jpg) | ![Schemat elektryczny](docs/images/schematic.jpg) |

### SWGT Intercom — Prototyp domofonu (ESP32-CAM + OV2640)
| Prototyp z przyciskiem dzwonka i anteną zewnętrzną |
| :---: |
| ![Prototyp domofonu ESP32-CAM](docs/images/intercom_prototype.jpg) |

---

## Aplikacja mobilna (`SWGT Smart Home`)

| Multi-Device Hub | Stacja pogodowa (Pulpit) | Parowanie BLE |
| :---: | :---: | :---: |
| ![Hub urządzeń SWGT](docs/images/app_hub.png) | ![Pulpit stacji pogodowej](docs/images/app_plant_dashboard.jpg) | ![Parowanie BLE SWGT](docs/images/app_ble_pairing.png) |

| Domofon — Podgląd na żywo (`LAN MJPEG`) | Domofon — Czuwanie (`Deep Sleep`) |
| :---: | :---: |
| ![Podgląd na żywo domofonu](docs/images/app_intercom_live.jpg) | ![Domofon w trybie Deep Sleep](docs/images/app_intercom_sleep.jpg) |

---

## Maszyny stanów (`FSM`)

### 1. Stacja pogodowa i nawadnianie (`src/weather_station/main_weather_station.cpp`)

```mermaid
flowchart TD
    A["Init (I/O, ID SWGT-XXXX)"] --> B["CheckButton (SW1 / SW2)"]
    B -->|"SW1 >= 10 s"| C["FactoryReset (czyści Wi-Fi, zostawia ID)"]
    C --> D["BlePairing (type=plant_station, skan Wi-Fi 2.4 GHz)"]
    B -->|"SW1 3-9 s lub brak Wi-Fi"| D
    B -->|"SW2 >= 1.5 s"| E["ConnectWiFi (manualWater=true)"]
    B -->|"Timer Deep Sleep / krótki klik"| F["ConnectWiFi (3 próby)"]
    D -->|OK| G["ReadSensors (BMP280, DHT11, Gleba x2, Woda)"]
    D -->|Timeout| J["DeepSleep (N min + wake SW1/SW2)"]
    E -->|OK lub offline| G
    F -->|OK| G
    F -->|Błąd| J
    G --> H["SyncCloud (pomiar + nastawy i czas Deep Sleep)"]
    H -->|"Harmonogram / auto-próg / SW2"| I["Watering (Wi-Fi OFF -> Soft-Start PWM 600 ms)"]
    H -->|Bez podlewania| J
    I --> J
```

### 2. Smart domofon z kamerą (`src/esp32_cam/main_cam.cpp`)

```mermaid
flowchart TD
    A["Init (I/O, ID SWGT-XXXX)"] --> B["CheckButton (PAIR/RST / Dzwonek IO13)"]
    B -->|"IO14 >= 10 s"| C["FactoryReset (czyści Wi-Fi)"]
    C --> D["BlePairing (type=intercom_cam, skan Wi-Fi 2.4 GHz)"]
    B -->|"IO14 3-9 s lub brak Wi-Fi"| D
    D -->|OK| R["Restart (zwalnia RAM przed kamerą)"]
    D -->|Timeout| H["DeepSleep (kamera OFF, EXT0 IO13)"]
    B -->|"Dzwonek IO13 / Start"| E["InitCamera (OV2640 PSRAM) + ConnectWiFi"]
    E --> F["RingCapture (zdjęcie JPEG -> chmura + push)"]
    F --> G["ActiveWindow (2 min: LAN MJPEG + opcja Cloud Live + Flash)"]
    G -->|"Przedłuż (+2 min) / Podtrzymuj"| G
    G -->|"Koniec okna / Uśpij teraz"| H
```

### Kluczowe mechanizmy wspólne (`src/common/`)
- **Trwałe ID płytki (`swgt_id`):** generowane raz z fabrycznego MAC (`SWGT-XXXX`); Factory Reset kasuje wyłącznie zapisane Wi-Fi (`swgt_wifi`).
- **Parowanie BLE ze skanem Wi-Fi 2.4 GHz:** przed startem BLE płytka skanuje widoczne sieci i przekazuje je aplikacji (`9a500005-...`) razem ze swoim typem (`plant_station` / `intercom_cam`). Aplikacja automatycznie rozpoznaje urządzenie i nadaje nazwę (`Stacja pogodowa 1`, `Domofon`).
- **Oszczędzanie energii (Deep Sleep):**
  - Stacja pogodowa usypia na konfigurowalny czas (`5 min` – `6 godz.`, domyślnie `30 min`) z dynamicznym progiem alertu braku pomiarów.
  - Domofon ESP32-CAM podczas uśpienia sprzętowo odcina zasilanie kamery OV2640 (`CAM_PIN_PWDN = HIGH` + `rtc_gpio_hold_en`), gasi diody `GPIO 33` i `GPIO 4` i budzi się natychmiast po zwarciu dzwonka **`IO13` → `GND`**.

---

## Pinout

### SWGT Plant (`ESP32-C3 SuperMini`)
| Pin | Złącze / Element | Funkcja |
| :--- | :--- | :--- |
| **GPIO 0 / 1** | `J2` / `J3` | Czujniki wilgotności gleby #1 i #2 (ADC1) |
| **GPIO 2** | `P8` | `DHT11` — wilgotność powietrza (z fallbackiem RTC) |
| **GPIO 3** | `SW1` (`R6` 10 kΩ) | Przycisk `PAIR/RST` (klik: wake, `3–9 s`: BLE, `≥ 10 s`: Factory Reset) |
| **GPIO 4** | `SW2` (`R7` 10 kΩ) | Przycisk `WAKE/WATER` (klik: wake, `≥ 1.5 s`: ręczne podlewanie) |
| **GPIO 5** | `Q1` / `J1` | Pompka 5 V — MOSFET `IRL540N` + `1N4007` (Soft-Start PWM 1 kHz, 600 ms) |
| **GPIO 7** | `J4` | Pływak poziomu wody (`INPUT_PULLUP`, `HIGH` = woda OK, `LOW` = brak wody) |
| **GPIO 8 / 9** | `P2` | Magistrala I2C (`SDA` / `SCL`) — `BMP280` |
| **GPIO 10** | `D1` | Dioda LED statusowa |

### SWGT Intercom (`AI-Thinker ESP32-CAM`)
| Pin | Funkcja | Uwagi |
| :--- | :--- | :--- |
| **GPIO 13** | Dzwonek (`SW_RING`) | Zwarcie do `GND` budzi z Deep Sleep (`EXT0`), zalecany pull-up `10 kΩ` do `3V3` |
| **GPIO 14** | Przycisk `PAIR/RST` | `3–9 s` = BLE, `≥ 10 s` = Factory Reset |
| **GPIO 4** | Dioda Flash LED | Doświetlenie sterowane z aplikacji (blokowane `LOW` w Deep Sleep) |
| **GPIO 32** | `CAM_PIN_PWDN` | Sprzętowe odcięcie zasilania kamery OV2640 (`HIGH` w Deep Sleep) |
| **GPIO 33** | Czerwona dioda statusowa | Active `LOW`, blokowana `HIGH` (zgaszona) w Deep Sleep |

---

## Struktura projektu

- `include/` — mapy pinów (`pins.h`, `pins_plant.h`, `pins_cam.h`) i szablon konfiguracji (`config_template.h`).
- `src/common/` — wspólny rdzeń SWGT (`ble_provisioning`, `wifi_manager_swgt`, `button_led`, `debug_telemetry`).
- `src/weather_station/` — firmware stacji pogodowej (`main_weather_station.cpp`, sensory, podlewanie, Deep Sleep).
- `src/esp32_cam/` — firmware domofonu (`main_cam.cpp`, sterownik OV2640, serwer MJPEG, upload JPEG i stan wybudzenia).
- `pcb_test/` — niezależny firmware diagnostyczny z lokalnym serwerem WWW do testowania PCB Rev 1.0.
- `tools/` — desktopowy programator i live FSM debugger GUI w Pythonie (`swgt_debug_gui.py`, `run_debug_gui.bat`) z wyborem firmware, trybem `Clean Start (Produkt)` i raportami `.txt`.
- `pcb/PlantWatering_PCB/` — schemat, projekt PCB (Altium Designer) i Gerbery.
- `app/` — aplikacja mobilna/webowa **SWGT Smart Home** (Multi-Device Hub, parowanie BLE ze skanem Wi-Fi, ekran stacji pogodowej, ekran domofonu z podglądem LAN MJPEG / Cloud Live, udostępnianie kodem, widżet Android).

---

## Szybki start

### Programator i Live FSM Debugger GUI (`tools/`)
```bash
tools\run_debug_gui.bat
```
*(Wybierasz docelowy firmware `main_weather_station.cpp` / `main_cam.cpp` / `pcb_test`, tryb `DEBUG`, `PRODUKT` lub `Clean Start (Produkt)` i podglądasz pracę na żywo.)*

### Kompilacja PlatformIO (CLI)
```bash
pio run -e esp32-c3-devkitm-1 -t upload   # Stacja pogodowa (PRODUKT)
pio run -e esp32-cam -t upload            # Domofon ESP32-CAM (PRODUKT)
pio run -e pcb-test -t upload             # Web PCB Tester
```

### Aplikacja Flutter (`SWGT Smart Home`)
```bash
cd app
flutter pub get
flutter test
flutter build apk --release
```
