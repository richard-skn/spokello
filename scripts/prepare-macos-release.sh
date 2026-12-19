#!/bin/bash
# Stage exactly the reviewed macOS artifacts. This never creates a tag or contacts GitHub.
set -euo pipefail
umask 077
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
local_build=0
if [[ ${1:-} == --local ]]; then local_build=1; shift; fi
[[ $# == 1 && $1 == /* ]] || stop 'Aufruf: ./scripts/prepare-macos-release.sh [--local] /absoluter/Pfad/zum/Signierschlüssel'
if ((local_build)); then
    ./scripts/verify-package.sh --local
else
    ./scripts/verify-package.sh
fi
version=$(plutil -extract WhisperlessVersion raw dist/release/Whisperless.app/Contents/Info.plist)
name="Whisperless-$version"
output="$PWD/dist/$name-macOS"
[[ ! -e $output && ! -L $output ]] || stop 'Der Ausgabeordner existiert bereits. Vorhandene Dateien bleiben unverändert.'
work=$(mktemp -d "$PWD/dist/.mac-release.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
for path in "dist/$name.dmg" "dist/installer/$name-macos-arm64.zip"; do
    install -m 644 "$path" "$path.sha256" "$work/"
    (cd "$work" && shasum -a 256 -c "${path##*/}.sha256")
done
python3 -I -B scripts/sign-updates.py "$work" --macos-only --key "$1"
python3 -I -B scripts/sign-updates.py "$work" --macos-only --verify
mv "$work" "$output"
printf 'Bereit zur Prüfung · sechs Dateien in %s\n' "$output"
