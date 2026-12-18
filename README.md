# SWGT Plant — ESP32-C3 Smart Plant Monitoring & Watering System

Autonomiczny system monitorowania warunków środowiskowych i automatycznego podlewania roślin oparty na **ESP32-C3 SuperMini**, dwuwarstwowej płytce PCB z **Altium Designer** oraz aplikacji **Flutter** (Android / Web).

Każda płytka przy pierwszym uruchomieniu generuje i trwale zapamiętuje w NVS swoje unikalne ID z rodziny **`SWGT-XXXX`** (na podstawie fabrycznego MAC), konfiguruje Wi-Fi przez **Bluetooth LE** i pracuje cyklicznie w trybie **Deep Sleep**.

---

## Sprzęt i projekt PCB (Rev 1.0 · 86.5 × 85.5 mm)

| Zmontowana płytka | Widok 3D (Altium) |
| :---: | :---: |
| ![Zmontowana płytka PCB](docs/images/pcb_assembled.jpg) | ![Widok 3D PCB](docs/images/pcb_3d.jpg) |

| Projekt 2D PCB | Schemat ideowy |
| :---: | :---: |
| ![Layout 2D PCB](docs/images/pcb_layout_2d.jpg) | ![Schemat elektryczny](docs/images/schematic.jpg) |

---

## Maszyna stanów (`AppState` FSM)

Cały cykl pracy firmware odbywa się jednorazowo w `setup()`, po czym układ usypia się na **30 minut** (lub do wciśnięcia dowolnego przycisku):

```mermaid
flowchart TD
    A["Init (I/O, odczyt/generacja SWGT-XXXX)"] --> B["CheckButton (SW1 / SW2)"]
    B -->|"SW1 >= 10 s"| C["FactoryReset (czyści Wi-Fi, zachowuje ID)"]
    C --> D["BlePairing (SWGT-XXXX, max 5 prób)"]
    B -->|"SW1 3-9 s lub brak Wi-Fi"| D
    B -->|"SW2 >= 1.5 s"| E["ConnectWiFi (manualWater=true)"]
    B -->|"Timer 30 min / krótki klik"| F["ConnectWiFi (3 próby)"]
    D -->|OK| G["ReadSensors (BMP280, DHT11, Gleba x2, Woda)"]
    D -->|Timeout| J["DeepSleep (30 min + wake SW1/SW2)"]
    E -->|OK lub offline| G
    F -->|OK| G
    F -->|Błąd| J
    G --> H["SyncCloud (wysyłka pomiaru + pobranie nastaw)"]
    H -->|"Harmonogram / auto-próg / SW2"| I["Watering (Wi-Fi OFF -> Soft-Start PWM 600 ms)"]
    H -->|Bez podlewania| J
    I --> J
```

### Kluczowe mechanizmy działania
- **Trwałe ID płytki (`swgt_id`):** generowane raz przy pierwszym starcie; Factory Reset kasuje wyłącznie dane Wi-Fi (`swgt_wifi`).
- **Odporność odczytu:** `BMP280` (temperatura i ciśnienie) wykrywany jest automatycznie na `0x76`/`0x77`; przy chwilowym braku odpowiedzi `DHT11` układ używa ostatniej poprawnej wilgotności z pamięci RTC, nie tracąc pozostałych pomiarów.
- **Bezpieczne podlewanie:** przed włączeniem pompki układ raportuje zdarzenie do chmury, **wyłącza radio Wi-Fi** (odciążenie linii 5 V) i rozpędza pompkę sprzętowym **Soft-Startem PWM 1 kHz** (`600 ms` rampa na `IRL540N`, zabezpieczenie `1–15 s` + kontrola poziomu wody `J4`).

### Obsługa przycisków i diody statusowej `D1`

| Przycisk / Zdarzenie | Akcja | Sygnalizacja `D1` (GPIO 10) |
| :--- | :--- | :--- |
| **`SW1` (`PAIR/RST`)** — krótki klik | Wybudzenie, pomiar i synchronizacja | Szybkie miganie (Wi-Fi) → 1 błyśnięcie (zapisano) |
| **`SW1` (`PAIR/RST`)** — przytrzymanie `3–9 s` | Tryb parowania Wi-Fi przez BLE | Wolne miganie (okno BLE) → szybkie miganie |
| **`SW1` (`PAIR/RST`)** — przytrzymanie `≥ 10 s` | Factory Reset (kasuje Wi-Fi, zostawia ID) | 5 szybkich błyśnięć → tryb BLE |
| **`SW2` (`WAKE/WATER`)** — krótki klik | Wybudzenie, pomiar i synchronizacja | Jak wyżej |
| **`SW2` (`WAKE/WATER`)** — przytrzymanie `≥ 1.5 s` | Ręczne podlewanie (działa też offline) | Światło ciągłe → 2 błyśnięcia → miganie podczas pracy pompki |

---

## Pinout (`ESP32-C3 SuperMini`)

| Pin | Złącze / Element | Funkcja |
| :--- | :--- | :--- |
| **GPIO 0** | `J2` (ARK 3-pin) | Czujnik wilgotności gleby #1 (ADC1) |
| **GPIO 1** | `J3` (ARK 3-pin) | Czujnik wilgotności gleby #2 (ADC1) |
| **GPIO 2** | `P8` (Header 1×3) | `DHT11` — wilgotność powietrza |
| **GPIO 3** | `SW1` (`R6` 10 kΩ) | Przycisk `PAIR/RST` (wybudzanie, BLE, Factory Reset) |
| **GPIO 4** | `SW2` (`R7` 10 kΩ) | Przycisk `WAKE/WATER` (wybudzanie, ręczne podlewanie) |
| **GPIO 5** | `Q1` / `J1` (`R3` 220 Ω, `R4` 10 kΩ) | Sterowanie pompką 5 V — MOSFET `IRL540N` + `1N4007` (PWM) |
| **GPIO 7** | `J4` (ARK 2-pin) | Czujnik poziomu wody (`INPUT_PULLUP`, `LOW` = OK) |
| **GPIO 8 / 9** | `P2` (Header 1×5) | Magistrala I2C (`SDA` / `SCL`) — `BMP280` |
| **GPIO 10** | `D1` (`R5` 220 Ω) | Dioda LED statusowa |

---

## Struktura projektu

- `include/` — mapa pinów i stałych (`pins.h`) oraz konfiguracja połączenia (`config_template.h`).
- `src/` — modularny firmware produkcyjny (`main`, `ble_provisioning`, `wifi_manager_swgt`, `sensors`, `irrigation`, `button_led`, `power_manager`, klient chmury).
- `pcb_test/` — niezależny firmware diagnostyczny z lokalnym serwerem WWW i podglądem każdego pinu PCB na żywo.
- `pcb/PlantWatering_PCB/` — schemat, projekt PCB (Altium Designer) i paczka produkcyjna Gerber.
- `app/` — aplikacja mobilna/webowa Flutter (parowanie BLE, kody dostępu, wykresy, harmonogram, powiadomienia, widżet Android).

---

## Szybki start

### Firmware produkcyjny (PlatformIO)
```bash
pio run -t upload
```
*(Jeśli układ śpi w Deep Sleep: przytrzymaj `BOOT`, kliknij `RST`, puść `BOOT`.)*

### Tester sprzętowy płytki (`pcb_test`)
```bash
pio run -e pcb-test -t upload -t monitor
```
*(Stawia Wi-Fi `SWGT-TEST` / `12345678` z panelem pod `http://192.168.4.1/`.)*

### Aplikacja Flutter
```bash
cd app
flutter pub get
flutter test
flutter build apk --release
```
