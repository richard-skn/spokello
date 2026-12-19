#!/bin/bash
# Reopen only this checkout's locally built DMG. No installation or permission changes.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# == 0 || ( $# == 1 && $1 == --repack ) ]] || stop 'Aufruf: ./scripts/verify-package.sh [--repack]'
[[ ! -L dist && ! -L dist/release && ! -L dist/installer ]] || stop 'Der Ausgabeordner ist ein symbolischer Link.'
app="$PWD/dist/release/Whisperless.app"
[[ -d $app && ! -L $app ]] || stop 'Die gebaute App fehlt.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Version.'
name="Whisperless-$version.dmg"
out="$PWD/dist"
ref=HEAD
if [[ ${1:-} == --repack ]]; then
    out="$out/installer"
    ref="v$version^{commit}"
fi
revision=$(git rev-parse --verify "$ref") || stop 'Kein passender Git-Stand.'
image="$out/$name"
for file in "$image" "$image.sha256" "$image.build.txt"; do
    [[ -s $file && -f $file && ! -L $file ]] || stop 'Eine Paketdatei fehlt oder ist ein Link.'
done
expected=$(cd "$out" && shasum -a 256 "$name")
[[ "$expected" == "$(cat "$image.sha256")" ]] || stop 'Prüfsumme stimmt nicht.'
cmp -s "$image.build.txt" "$app/Contents/Resources/Build.txt" || stop 'Die Builddaten weichen ab.'
grep -Fxq "Commit $revision" "$image.build.txt" || stop 'Die App stammt nicht aus dem erwarteten Git-Stand.'
hdiutil verify -quiet "$image"

zip="Whisperless-$version-Installer.zip"
package="$PWD/dist/installer/$zip"
[[ -f $package && ! -L $package && -f $package.sha256 && ! -L $package.sha256 &&
    $(cd dist/installer && shasum -a 256 "$zip") == "$(cat "$package.sha256")" ]] || stop 'Installer-ZIP fehlt oder ist verändert.'
work=$(mktemp -d "$PWD/dist/.verify.XXXXXXXX")
mountdir="$work/mount"
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then hdiutil detach -quiet "$mountdir" || return 1; fi
    [[ ! -d $mountdir ]] || rmdir "$mountdir" || return 1
    rm -rf -- "$work"
}
trap cleanup EXIT
ditto -x -k "$package" "$work/installer"
installer="$work/installer/Whisperless installieren.app"
[[ -d $installer && ! -L $installer && $(plutil -extract CFBundleIdentifier raw "$installer/Contents/Info.plist") == app.whisperless.installer ]] || stop 'Falscher Installer.'
codesign --verify --strict --deep "$installer"
for permission in NSMicrophoneUsageDescription NSAudioCaptureUsageDescription; do
    if plutil -extract "$permission" raw "$installer/Contents/Info.plist" >/dev/null 2>&1; then
        stop 'Der Installer darf keine Aufnahmeberechtigung anfordern.'
    fi
done
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --readOnly --nobrowse --mountPoint "$mountdir" "$image" >/dev/null
else
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mountdir" "$image"
fi
mounted=1
copy="$mountdir/Whisperless.app"
[[ -d $copy && ! -L $copy && $(readlink "$mountdir/Applications") == /Applications &&
   -s $mountdir/.DS_Store && -s $mountdir/.background.tiff && -s $mountdir/.VolumeIcon.icns ]] ||
   stop 'Die Finder-Darstellung ist unvollständig.'
/usr/bin/python3 -I -B scripts/verify-dmg.py "$mountdir" --classic || stop 'Die Finder-Darstellung ist ungültig.'
[[ $(plutil -extract CFBundleIdentifier raw "$copy/Contents/Info.plist") == app.whisperless.macos ]] ||
   stop 'Falsche App-Kennung.'
build=$(plutil -extract CFBundleVersion raw "$copy/Contents/Info.plist")
[[ $build =~ ^[1-9][0-9]*$ && $build == "$(plutil -extract CFBundleVersion raw macOS/Resources/Info.plist)" &&
   $(plutil -extract CFBundleShortVersionString raw "$copy/Contents/Info.plist") == "${version%%[-+]*}" ]] ||
   stop 'Versionsangaben der Mac-App passen nicht zum Quellstand.'
printf 'Mac-App %s · Build %s\n' "$version" "$build"
codesign --verify --deep --strict "$copy"
helper="$copy/Contents/Helpers/whisper-cli"
[[ -x $helper && ! -L $helper && -s $copy/Contents/Resources/WhisperNotices.txt &&
   $(lipo -archs "$helper") == arm64 ]] || stop 'Der lokale Sprachdienst oder die Lizenzhinweise fehlen.'
codesign --verify --strict "$helper"
[[ $(env -i "$helper" --version) == 'whisper.cpp version: 1.9.6' ]] || stop 'Falscher lokaler Sprachdienst.'
./scripts/dependency-report.py --notices
cmp -s target/dependency-notices.txt "$copy/Contents/Resources/ThirdPartyNotices.txt" ||
    stop 'Die Lizenzhinweise der Rust-Pakete passen nicht zum Build.'
[[ $(lipo -archs "$copy/Contents/MacOS/Whisperless") == arm64 ]] || stop 'Falsche Architektur.'
diff -qr "$app/Contents" "$copy/Contents" > /dev/null || stop 'App und Installationsabbild weichen voneinander ab.'
diff -qr "$installer/Contents/Helpers/Whisperless.app/Contents" "$copy/Contents" >/dev/null ||
    stop 'Der Installer enthält eine andere App als die DMG-Datei.'
printf 'Geprüft · %s\n' "$expected"
cat "$image.build.txt"
