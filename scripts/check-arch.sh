#!/bin/sh
# Nur Dateiprüfungen. Keine Abfrage von Geräten, Diensten, Fenstern oder Geheimnissen.
set -eu
PATH=/usr/bin:/bin
export PATH

usage() { printf '%s\n' 'Aufruf: ./scripts/check-arch.sh [--build | --prebuilt]'; }
case "$#:${1-}" in
    0:) build=0 ;;
    1:--build) build=1 ;;
    1:--prebuilt) build=2 ;;
    1:--help|1:-h) usage; exit 0 ;;
    *) usage >&2; exit 64 ;;
esac

if [ "$(/usr/bin/uname -s)" != Linux ] || [ "$(/usr/bin/uname -m)" != x86_64 ] || [ ! -f /etc/arch-release ]; then
    printf '%s\n' 'Nur für Arch Linux auf x86_64, einschließlich Omarchy. Hier wurde nichts geprüft.' >&2
    exit 2
fi

missing=0
check_file() {
    case "$1" in
        tool) path=$(command -v "$2" 2>/dev/null || :) ;;
        *) path=$2 ;;
    esac
    if [ -f "$path" ] && [ -s "$path" ] && {
        if [ "$1" = data ]; then [ -r "$path" ]; else [ -x "$path" ]; fi
    }; then
        result='Vorhanden'
    elif [ "$1" = optional ]; then
        result='Optional fehlt'
    else
        result='Fehlt'
        missing=1
    fi
    printf '%-16s %s (%s)\n' "$result" "$2" "$3"
}

printf '%s\n' 'Spokello · Laufzeit'
check_file program /usr/bin/pw-record pipewire-audio
check_file program /usr/bin/pipewire pipewire
check_file data /usr/lib/libssl.so openssl
check_file data /usr/lib/libcrypto.so openssl
check_file data /etc/ssl/cert.pem ca-certificates

printf '%s\n' 'Sitzung und Zusatzfunktionen'
check_file optional /usr/bin/secret-tool 'libsecret für Cloud-Schlüssel'
if [ -x /usr/bin/whisper-cli ] || [ ! -x /usr/local/bin/whisper-cli ]; then
    check_file optional /usr/bin/whisper-cli 'whisper-cpp für lokale Diktate'
else
    check_file optional /usr/local/bin/whisper-cli 'whisper.cpp für lokale Diktate'
fi
check_file optional /usr/bin/wireplumber 'wireplumber oder anderer Sitzungsmanager'
check_file optional /usr/bin/Hyprland hyprland
check_file optional /usr/bin/hyprctl 'hyprland, unter Hyprland erforderlich'
check_file program /usr/bin/loginctl systemd
check_file optional /usr/bin/wl-copy wl-clipboard
check_file optional /usr/bin/notify-send libnotify

if [ "$build" = 2 ]; then
    printf '%s\n' 'Vorgebautes Programm'
    check_file program /lib64/ld-linux-x86-64.so.2 glibc
    check_file data /usr/lib/libcrypto.so.4 openssl
    check_file data /usr/lib/libssl.so.4 openssl
elif [ "$build" = 1 ]; then
    printf '%s\n' 'Lokaler Build'
    check_file tool cargo rust
    check_file tool rustc rust
    check_file tool cc gcc
    check_file tool pkg-config pkgconf
    check_file data /usr/include/openssl/ssl.h openssl
    check_file data /usr/lib/pkgconfig/openssl.pc openssl
fi

printf '%s\n' 'Für Diktate sind eine aktive Sitzung und PipeWire nötig.' \
    'Lokal brauchst du whisper-cli und ein geladenes Modell, für Cloud-Schlüssel einen entsperrbaren Secret Service.' \
    'Die Prüfung startet keine Programme der App und bestätigt weder Versionen noch laufende Dienste.'
exit "$missing"
