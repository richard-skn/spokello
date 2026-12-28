#!/bin/bash
# Wrap an existing signed release without changing the app, signature or permissions.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }
[[ $# == 0 || ( $# == 1 && ${1:-} == --local-repack ) ]] || stop 'Aufruf: ./scripts/package-installer.sh [--local-repack]'
app="$PWD/dist/release/Spokello.app"
out="$PWD/dist/installer"
[[ ! -L $out ]] || stop 'Ungültiger Installer-Ordner.'
if [[ ${1:-} == --local-repack ]]; then out="$out/local"; fi
[[ ! -L dist && ! -L dist/release && ! -L $app && ! -L $out &&
    -d $app && -x $app/Contents/MacOS/Spokello && -x $app/Contents/Helpers/spokello-mcp &&
    $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.whisperless.macos &&
    $(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist") == Spokello ]] ||
    stop 'Bitte zuerst die Mac-App als Release bauen.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ &&
   $(head -n 1 "$app/Contents/Resources/Build.txt") == "Spokello $version (release)" ]] || stop 'Kein Release.'
source scripts/mac-signing.sh
mac_signing_init release
mac_verify_app "$app"
mkdir -p "$out"
name="Spokello-$version-Installer.zip"
update="Spokello-$version-macos-arm64.zip"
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
# Keep the staging area private, but produce a readable installer for all users.
umask 022
bundle="$work/Spokello installieren.app"
contents="$bundle/Contents"
mkdir -p "$contents"/{MacOS,Resources,Helpers}
mkdir -p "$contents/Resources/Localization"
install -m 644 scripts/installer-locales/*.json "$contents/Resources/Localization/"
ditto --norsrc --noextattr --noacl "$app" "$contents/Helpers/Spokello.app"
cp "$app/Contents/Resources/Icon.icns" "$contents/Resources/Icon.icns"
plist="$contents/Info.plist"
cp "$app/Contents/Info.plist" "$plist"
plutil -remove NSMicrophoneUsageDescription "$plist"
plutil -remove NSAudioCaptureUsageDescription "$plist"
plutil -replace CFBundleIdentifier -string app.whisperless.installer "$plist"
plutil -replace CFBundleName -string "Spokello installieren" "$plist"
plutil -replace CFBundleDisplayName -string "Spokello installieren" "$plist"
plutil -replace CFBundleExecutable -string SpokelloInstaller "$plist"
# Keep the on-disk name used by the DMG and installer scripts. Finder uses
# the same localized title as the window, including on non-German Macs.
for directory in macOS/Resources/*.lproj; do
    locale=${directory##*/}
    title="Spokello installieren"
    if [[ $locale != de.lproj ]]; then
        title=$(plutil -extract "$title" raw "$contents/Resources/Localization/${locale%.lproj}.json")
    fi
    [[ -n $title ]] || stop 'Der lokalisierte Installername fehlt.'
    mkdir "$contents/Resources/$locale"
    strings="$contents/Resources/$locale/InfoPlist.strings"
    plutil -create binary1 "$strings"
    plutil -insert CFBundleName -string "$title" "$strings"
    plutil -insert CFBundleDisplayName -string "$title" "$strings"
done
flags=(-parse-as-library -swift-version 5 -target arm64-apple-macosx14.0)
windowSources=(scripts/installer-*.swift macOS/System/Localization.swift)
xcrun swiftc "${flags[@]}" -warnings-as-errors -O -whole-module-optimization -file-prefix-map "$PWD=." -file-prefix-map "$HOME=~" \
   -Xlinker -dead_strip -Xlinker -oso_prefix -Xlinker "$PWD/" \
   "${windowSources[@]}" -o "$contents/MacOS/SpokelloInstaller"
mac_sign "$bundle" app.whisperless.installer
mac_verify_signature "$bundle" app.whisperless.installer
ditto -c -k --keepParent --norsrc --noextattr --noacl "$bundle" "$work/$name"
ditto -x -k "$work/$name" "$work/verify"
codesign --verify --strict --deep "$work/verify/Spokello installieren.app"
diff -qr "$app/Contents" "$work/verify/Spokello installieren.app/Contents/Helpers/Spokello.app/Contents"
# The updater expects the application directly, with no installer or resource fork metadata.
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$work/$update"
ditto -x -k "$work/$update" "$work/direct"
codesign --verify --strict --deep "$work/direct/Spokello.app"
diff -qr "$app" "$work/direct/Spokello.app"
for archive in "$name" "$update"; do
    (cd "$work" && shasum -a 256 "$archive" > "$archive.sha256")
    mv "$work/$archive" "$work/$archive.sha256" "$out/"
done
cat "$out/$name.sha256"
