#!/bin/bash
# Wrap an existing signed release without changing the app, signature or permissions.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# == 0 || ( $# == 1 && ${1:-} == --local-repack ) ]] || stop 'Aufruf: ./scripts/package-installer.sh [--local-repack]'
app="$PWD/dist/release/Whisperless.app"
out="$PWD/dist/installer"
[[ ! -L $out ]] || stop 'Ungültiger Installer-Ordner.'
if [[ ${1:-} == --local-repack ]]; then out="$out/local"; fi
[[ ! -L dist && ! -L dist/release && ! -L $app && ! -L $out &&
    -d $app && $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.whisperless.macos ]] ||
    stop 'Bitte zuerst die Mac-App als Release bauen.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ &&
   $(head -n 1 "$app/Contents/Resources/Build.txt") == "Whisperless $version (release)" ]] || stop 'Kein Release.'
codesign --verify --deep --strict "$app"
mkdir -p "$out"
name="Whisperless-$version-Installer.zip"
update="Whisperless-$version-macos-arm64.zip"
for archive in "$name" "$update"; do
    for file in "$out/$archive" "$out/$archive.sha256"; do
        [[ ! -L $file && ( ! -e $file || -f $file ) ]] || stop 'Unbekanntes Ausgabeziel.'
    done
    if [[ -e $out/$archive || -e $out/$archive.sha256 ]]; then
        [[ -f $out/$archive && -f $out/$archive.sha256 &&
           $(cd "$out" && shasum -a 256 "$archive") == "$(cat "$out/$archive.sha256")" ]] ||
            stop 'Vorhandenes Paket verändert.'
    fi
done
work=$(mktemp -d "$out/.installer.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
bundle="$work/Whisperless installieren.app"
contents="$bundle/Contents"
mkdir -p "$contents"/{MacOS,Resources,Helpers}
ditto --norsrc --noextattr --noacl "$app" "$contents/Helpers/Whisperless.app"
cp "$app/Contents/Resources/Icon.icns" "$contents/Resources/Icon.icns"
plist="$contents/Info.plist"
cp "$app/Contents/Info.plist" "$plist"
plutil -remove NSMicrophoneUsageDescription "$plist"
plutil -remove NSAudioCaptureUsageDescription "$plist"
plutil -replace CFBundleIdentifier -string app.whisperless.installer "$plist"
plutil -replace CFBundleName -string "Whisperless installieren" "$plist"
plutil -replace CFBundleDisplayName -string "Whisperless installieren" "$plist"
plutil -replace CFBundleExecutable -string WhisperlessInstaller "$plist"
flags=(-parse-as-library -swift-version 5 -target arm64-apple-macosx14.0)
xcrun swiftc "${flags[@]}" -warnings-as-errors -O -whole-module-optimization -file-prefix-map "$PWD=." -file-prefix-map "$HOME=~" \
   -Xlinker -dead_strip -Xlinker -oso_prefix -Xlinker "$PWD/" \
   scripts/installer-*.swift -o "$contents/MacOS/WhisperlessInstaller"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --deep "$bundle"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$bundle" "$work/$name"
ditto -x -k "$work/$name" "$work/verify"
codesign --verify --strict --deep "$work/verify/Whisperless installieren.app"
diff -qr "$app/Contents" "$work/verify/Whisperless installieren.app/Contents/Helpers/Whisperless.app/Contents"
# The updater expects the application directly, with no installer or resource fork metadata.
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$work/$update"
ditto -x -k "$work/$update" "$work/direct"
codesign --verify --strict --deep "$work/direct/Whisperless.app"
diff -qr "$app" "$work/direct/Whisperless.app"
for archive in "$name" "$update"; do
    (cd "$work" && shasum -a 256 "$archive" > "$archive.sha256")
    mv "$work/$archive" "$work/$archive.sha256" "$out/"
done
cat "$out/$name.sha256"
