# SWGT Plant Rev 1.0 — PCB Hardware Tester

Niezależny firmware diagnostyczny do uruchamiania i testowania płytki PCB z podglądem każdego pinu `ESP32-C3 SuperMini` na żywo przez stronę WWW (odświeżanie co `100 ms`).

## Funkcje
- Interaktywna mapa SVG płytki i tabela stanu wszystkich pinów `U1` (`GPIO0`–`GPIO10`).
- Przyciski fizyczne `SW1` (`GPIO3`) i `SW2` (`GPIO4`) z licznikiem kliknięć.
- Dioda statusowa `D1` (`GPIO10`): `OFF`, `ON`, `BLINK` (`200 ms / 500 ms / 1 s`).
- MOSFET `Q1` / pompka `J1` (`GPIO5`): sprzętowy PWM `1 kHz` z regulowanym Soft-Startem (`0–1000 ms`) i limitem mocy (`20–100%`).
- Skaner magistrali I2C i odczyt `BMP280` (`P2`, `SDA=8`, `SCL=9`), `DHT11` (`P8`, `GPIO2`), czujników gleby `J2`/`J3` (`GPIO0`/`GPIO1`) i czujnika poziomu wody `J4` (`GPIO7`).

## Kompilacja i wgrywanie
Z katalogu głównego projektu:

```powershell
pio run -e pcb-test -t upload -t monitor
```

Po starcie płytka:
1. Zawsze uruchamia własny Access Point: Wi-Fi **`SWGT-TEST`**, hasło **`12345678`** → `http://192.168.4.1/`.
2. Automatycznie łączy się też z siecią Wi-Fi zapisaną wcześniej w pamięci NVS płytki (`swgt_wifi`) i wypisuje jej adres LAN na porcie szeregowym (`115200` baud).
3. Opcjonalnie można podać tymczasowe Wi-Fi flagami kompilacji bez wpisywania hasła do kodu:
   ```powershell
   $env:PLATFORMIO_BUILD_FLAGS='-D TEST_WIFI_SSID=\"NazwaSieci\" -D TEST_WIFI_PASS=\"Haslo\"'
   pio run -e pcb-test -t upload
   ```

## Powrót do firmware produkcyjnego
```powershell
pio run -t upload
```
