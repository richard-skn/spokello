#!/bin/bash
# Wrap an existing signed release without changing the app, signature or permissions.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# == 0 ]] || stop 'Aufruf: ./scripts/package-installer.sh'
app="$PWD/dist/release/Whisperless.app"
out="$PWD/dist/installer"
[[ ! -L dist && ! -L dist/release && ! -L $app && ! -L $out &&
    -d $app && $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.whisperless.macos ]] ||
    stop 'Bitte zuerst die Mac-App als Release bauen.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ &&
   $(head -n 1 "$app/Contents/Resources/Build.txt") == "Whisperless $version (release)" ]] || stop 'Kein Release.'
codesign --verify --deep --strict "$app"
mkdir -p "$out"
name="Whisperless-$version-Installer.zip"
for file in "$out/$name" "$out/$name.sha256"; do
    [[ ! -L $file && ( ! -e $file || -f $file ) ]] || stop 'Unbekanntes Ausgabeziel.'
done
if [[ -e $out/$name || -e $out/$name.sha256 ]]; then
    [[ -f $out/$name && -f $out/$name.sha256 &&
       $(cd "$out" && shasum -a 256 "$name") == "$(cat "$out/$name.sha256")" ]] || stop 'Vorhandenes Paket verändert.'
fi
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
xcrun swiftc "${flags[@]}" -O -whole-module-optimization -file-prefix-map "$PWD=." -file-prefix-map "$HOME=~" \
   -Xlinker -dead_strip -Xlinker -oso_prefix -Xlinker "$PWD/" \
   scripts/installer-*.swift -o "$contents/MacOS/WhisperlessInstaller"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --deep "$bundle"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$bundle" "$work/$name"
ditto -x -k "$work/$name" "$work/verify"
codesign --verify --strict --deep "$work/verify/Whisperless installieren.app"
diff -qr "$app/Contents" "$work/verify/Whisperless installieren.app/Contents/Helpers/Whisperless.app/Contents"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
mv "$work/$name" "$work/$name.sha256" "$out/"
cat "$out/$name.sha256"
