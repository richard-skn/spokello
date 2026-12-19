#!/bin/bash
# Reopen only this checkout's locally built DMG. No installation or permission changes.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# == 0 ]] || stop 'Aufruf: ./scripts/verify-package.sh'
[[ ! -L dist && ! -L dist/release ]] || stop 'Der Ausgabeordner ist ein symbolischer Link.'
app="$PWD/dist/release/Whisperless.app"
[[ -d $app && ! -L $app ]] || stop 'Die gebaute App fehlt.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Version.'
name="Whisperless-$version.dmg"
image="$PWD/dist/$name"
for file in "$image" "$image.sha256" "$image.build.txt"; do
    [[ -s $file && -f $file && ! -L $file ]] || stop 'Eine Paketdatei fehlt oder ist ein Link.'
done
expected=$(cd dist && shasum -a 256 "$name")
[[ "$expected" == "$(cat "$image.sha256")" ]] || stop 'Prüfsumme stimmt nicht.'
cmp -s "$image.build.txt" "$app/Contents/Resources/Build.txt" || stop 'Die Builddaten weichen ab.'
grep -Fxq "Commit $(git rev-parse --verify HEAD)" "$image.build.txt" || stop 'Die App stammt nicht aus dem unveränderten aktuellen Commit.'
hdiutil verify -quiet "$image"

mountdir=$(mktemp -d "$PWD/dist/.verify.XXXXXXXX")
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then hdiutil detach -quiet "$mountdir" || return 1; fi
    [[ ! -d $mountdir ]] || rmdir "$mountdir"
}
trap cleanup EXIT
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
[[ $(plutil -extract CFBundleIdentifier raw "$copy/Contents/Info.plist") == app.whisperless.macos ]] ||
   stop 'Falsche App-Kennung.'
build=$(plutil -extract CFBundleVersion raw "$copy/Contents/Info.plist")
[[ $build =~ ^[1-9][0-9]*$ && $build == "$(plutil -extract CFBundleVersion raw macOS/Resources/Info.plist)" &&
   $(plutil -extract CFBundleShortVersionString raw "$copy/Contents/Info.plist") == "${version%%[-+]*}" ]] ||
   stop 'Versionsangaben der Mac-App passen nicht zum Quellstand.'
printf 'Mac-App %s · Build %s\n' "$version" "$build"
codesign --verify --deep --strict "$copy"
./scripts/dependency-report.py --notices
cmp -s target/dependency-notices.txt "$copy/Contents/Resources/ThirdPartyNotices.txt" ||
    stop 'Die Lizenzhinweise der Rust-Pakete passen nicht zum Build.'
[[ $(lipo -archs "$copy/Contents/MacOS/Whisperless") == arm64 ]] || stop 'Falsche Architektur.'
diff -qr "$app/Contents" "$copy/Contents" > /dev/null || stop 'App und Installationsabbild weichen voneinander ab.'
printf 'Geprüft · %s\n' "$expected"
cat "$image.build.txt"
