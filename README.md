# SWGT Plant — ESP32-C3 Smart Plant Monitoring & Watering System

System monitorowania parametrów środowiskowych i automatycznego podlewania roślin oparty na **ESP32-C3 SuperMini**, bazie **Supabase (PostgreSQL)**, aplikacji mobilnej **Flutter (Android + Chrome Web Bluetooth)** oraz projekcie PCB w **Altium Designer**.

## Architektura

Firmware mikrokontrolera (`src/`) działa jako deterministyczna maszyna stanów (FSM) w pętli Deep Sleep:

1. **Wybudzenie z timera (co 30 min)** — łączenie z zapamiętaną siecią Wi-Fi (3 próby), odczyt czujników, synchronizacja z Supabase (`measurements` + `devices`), ewentualne uruchomienie pompki oraz powrót do Deep Sleep.
2. **Wybudzenie przyciskiem (`GPIO 3`)**:
   - **Krótkie naciśnięcie** — natychmiastowy cykl pomiaru i synchronizacji.
   - **Przytrzymanie 3–9 s** — tryb parowania **Bluetooth Low Energy (BLE)** (`SWGT-XXXX`, max 5 prób połączenia z Wi-Fi).
   - **Przytrzymanie ≥ 10 s** — Factory Reset (czyszczenie zapamiętanego Wi-Fi z NVS i uruchomienie trybu parowania BLE).

## Struktura repozytorium

- `include/pins.h` — mapa pinów i stałe czasowe ESP32-C3.
- `src/` — modularny firmware ESP32-C3 (`main`, `ble_provisioning`, `wifi_manager_swgt`, `sensors`, `supabase_client`, `irrigation`, `button_led`, `power_manager`).
- `supabase/schema.sql` — schemat tabel `measurements` i `devices` (z kolumną `share_code`) oraz polityki RLS.
- `app/` — aplikacja Flutter: parowanie BLE (Android + Chrome), dołączanie tajnym kodem dostępu (`XXXX-XXXX`), wykresy historii, harmonogram podlewania, powiadomienia systemowe, synchronizacja w tle (`workmanager`) i natywny widżet ekranu głównego Androida.
- `pcb/PlantWatering_PCB/` — projekt schematu i płytki PCB (Altium Designer).
- `tools/program_esp.sh` — skrypt kompilacji i wgrywania firmware na ESP32-C3.

## Pinout (ESP32-C3 SuperMini)

| Linia / Komponent | Pin ESP32-C3 | Uwagi |
|---|---|---|
| Czujnik wilgotności gleby #1 | GPIO 0 | ADC1 (`ENABLE_SOIL_SENSORS`) |
| Czujnik wilgotności gleby #2 | GPIO 1 | ADC1 (`ENABLE_SOIL_SENSORS`) |
| DHT11 (temperatura / wilgotność) | GPIO 2 | Linia 1-Wire |
| Przycisk Wake / BLE / Reset | GPIO 3 | Zewnętrzny pull-up 10kΩ do 3.3V, zwarcie do GND |
| Sterowanie pompką 5V (MOSFET) | GPIO 5 | IRL540N / zabezpieczenie 1–15 s |
| Pływak poziomu wody (ZP5210) | GPIO 7 | `INPUT_PULLUP` (`ENABLE_WATER_LEVEL_SENSOR`) |
| I2C SDA (BMP280) | GPIO 8 | 3.3V, adres `0x76` |
| I2C SCL (BMP280) | GPIO 9 | 3.3V |
| LED Status | GPIO 10 | Sygnalizacja trybu BLE / Wi-Fi / błędu |

## Baza danych (Supabase)

Wykonaj pełny schemat z pliku `supabase/schema.sql` w Supabase SQL Editor. Tabela `devices` przechowuje konfigurację podlewania oraz unikalny tajny kod dostępu (`share_code`), który właściciel może wygenerować w aplikacji (**Ustawienia → Udostępnij urządzenie**) i przekazać kolejnej osobie.

## Kompilacja i uruchomienie

### Firmware ESP32-C3 (PlatformIO)

1. Utwórz `include/config.h` na podstawie `include/config_template.h` z własnym `SUPABASE_URL` i `SUPABASE_KEY`.
2. Zbuduj i wgraj:
   ```bash
   pio run -t upload
   ```
   *(Jeśli płytka śpi w Deep Sleep: przytrzymaj `BOOT`, naciśnij `RESET`, puść `BOOT`).*

### Aplikacja Flutter

Skonfiguruj własny adres i klucz anonimowy Supabase przez `--dart-define`:

```bash
cd app
flutter pub get
flutter test
flutter run -d chrome --web-port 8844 \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
```
