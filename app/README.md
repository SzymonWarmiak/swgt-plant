# Meteo Home - aplikacja Flutter

Aplikacja mobilna dla stacji ESP32-C3. Pobiera pomiary z Supabase, obsługuje
wiele urządzeń po `device_id` i zapisuje polecenia nawadniania w modelu
pull-on-wakeup.

## Uruchomienie

```bash
flutter pub get
flutter run
```

## Funkcje

- jawne stany ładowania, pustej tabeli i błędu połączenia,
- pulpit temperatury, wilgotności powietrza, ciśnienia i gleby,
- status stacji wyliczany z czasu ostatniego pomiaru,
- onboarding i lokalne zapamiętanie urządzenia,
- automatyczne odświeżanie co 30 sekund, zatrzymywane w tle,
- ręczne i automatyczne podlewanie przez tabelę `devices`,
- harmonogram, próg wilgotności oraz czas pracy pompki,
- trwały motyw ciemny i ustawienia aplikacji,
- ręcznie włączany, interaktywny tryb symulacyjny z danymi gleby,
  poziomem wody i lokalną symulacją podlewania.

## Supabase

Przed użyciem nowego flow uruchom skrypt [schema.sql](../supabase/schema.sql)
w SQL Editorze Supabase. Dodaje tabelę `devices` oraz opcjonalne kolumny nowych
czujników do `measurements`.

Do aplikacji mobilnej trafia klucz `anon`, dlatego bezpieczeństwo zależy od
polityk RLS. Polityki w skrypcie są przeznaczone dla prototypu bez logowania.
Przed publicznym wdrożeniem należy dodać uwierzytelnianie lub sekret parowania
urządzenia i zawęzić polityki do właściciela konkretnego `device_id`.
