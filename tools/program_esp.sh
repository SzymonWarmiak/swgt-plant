#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

UPLOAD_PORT="${1:-}"
TARGET_ENV="${2:-esp32-c3-devkitm-1}"

PIO_CMD="pio"
if ! command -v pio &> /dev/null; then
    POSSIBLE_PATHS=(
        "$HOME/.platformio/penv/Scripts/pio.exe"
        "$HOME/.platformio/penv/Scripts/platformio.exe"
        "$HOME/.platformio/penv/bin/pio"
        "/c/Users/$USER/.platformio/penv/Scripts/pio.exe"
        "/c/Users/$USERNAME/.platformio/penv/Scripts/pio.exe"
    )
    for pio_path in "${POSSIBLE_PATHS[@]}"; do
        if [ -f "$pio_path" ]; then
            PIO_CMD="$pio_path"
            break
        fi
    done
    if [ "$PIO_CMD" = "pio" ]; then
        echo "Blad: Nie znaleziono polecenia pio w domyslnych lokalizacjach."
        exit 1
    fi
fi

cd "$ROOT_DIR" || exit 1

if [ -z "$UPLOAD_PORT" ]; then
    "$PIO_CMD" run -e "$TARGET_ENV" --target upload
else
    "$PIO_CMD" run -e "$TARGET_ENV" --target upload --upload-port "$UPLOAD_PORT"
fi
