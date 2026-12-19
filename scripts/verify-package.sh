#!/bin/bash
# Reopen only this checkout's locally built DMG. No installation or permission changes.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
check_tree() {
    local invalid
    [[ ! -L $1 && -d $1 ]] && invalid=$(find "$1" ! -type d ! -type f -print -quit) && [[ -z $invalid ]] ||
        stop 'Ein App-Ordner fehlt oder enthält Links oder Sonderdateien.'
}
mode=${1:-}
[[ $# == 0 || ( $# == 1 && ( $mode == --repack || $mode == --local || $mode == --local-repack ) ) ]] ||
    stop 'Aufruf: ./scripts/verify-package.sh [--repack | --local | --local-repack]'
out="$PWD/dist"
archives="$out/installer"
case $mode in
    --local-repack) archives="$archives/local"; out=$archives ;;
    --repack) out=$archives ;;
esac
[[ ! -L dist && ! -L dist/release && ! -L dist/installer && ! -L $archives ]] || stop 'Der Ausgabeordner ist ein symbolischer Link.'
app="$PWD/dist/release/Whisperless.app"
check_tree "$app"
codesign --verify --deep --strict "$app"
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Version.'
name="Whisperless-$version.dmg"
ref=HEAD
if [[ $mode == --repack ]]; then
    ref="v$version^{commit}"
fi
revision=$(git rev-parse --verify "$ref") || stop 'Kein passender Git-Stand.'
if [[ $mode == --local || $mode == --local-repack ]]; then
    # Local checks never certify a clean commit or a version tag.
    [[ $(awk -F'"' '/^version[[:space:]]*=/ {print $2; exit}' crates/core/Cargo.toml) == "$version" ]] ||
        stop 'Die lokale App passt nicht zur Projektversion.'
    stamp=$(/usr/bin/python3 -I scripts/mac-build-id.py)
    printf '%s\n' 'Lokale Paketprüfung. Der Build enthält unveröffentlichte Änderungen.'
elif [[ $mode == --repack && $(sed -n '2p' "$app/Contents/Resources/Build.txt") == "Commit $revision" ]]; then
    stamp="Commit $revision"
else
    [[ $(git rev-parse --verify HEAD) == "$revision" && -z $(git --no-optional-locks status --porcelain) ]] ||
        stop 'Ein sauberer Quellstand ist erforderlich. Für lokale Pakete gibt es --local.'
    stamp=$(/usr/bin/python3 -I scripts/mac-build-id.py)
fi
image="$out/$name"
for file in "$image" "$image.sha256" "$image.build.txt"; do
    [[ -s $file && -f $file && ! -L $file ]] || stop 'Eine Paketdatei fehlt oder ist ein Link.'
done
expected=$(cd "$out" && shasum -a 256 "$name")
[[ "$expected" == "$(cat "$image.sha256")" ]] || stop 'Prüfsumme stimmt nicht.'
cmp -s "$image.build.txt" "$app/Contents/Resources/Build.txt" || stop 'Die Builddaten weichen ab.'
[[ $(head -n 1 "$image.build.txt") == "Whisperless $version (release)" &&
   $(sed -n '2p' "$image.build.txt") == "$stamp" ]] || stop 'Die App stammt nicht aus dem erwarteten Git-Stand.'
hdiutil verify -quiet "$image"

zip="Whisperless-$version-Installer.zip"
package="$archives/$zip"
[[ -f $package && ! -L $package && -f $package.sha256 && ! -L $package.sha256 ]] &&
    (cd "$archives" && shasum -a 256 "$zip" | cmp -s - "$zip.sha256") ||
    stop 'Installer-ZIP fehlt oder ist verändert.'
work=$(mktemp -d "$PWD/dist/.verify.XXXXXXXX")
mountdir="$work/mount"
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then hdiutil detach -quiet "$mountdir" || return 1; fi
    [[ ! -d $mountdir ]] || rmdir "$mountdir" || return 1
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
# Preserve the old local Alpha 6/7 verification path.
update="Whisperless-$version-macos-arm64.zip"
if [[ -e "$archives/$update" || -L "$archives/$update" || -e "$archives/$update.sha256" ||
      $(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist") -ge 8 ]]; then
    [[ -f $archives/$update && ! -L $archives/$update && -f $archives/$update.sha256 &&
        ! -L $archives/$update.sha256 ]] &&
        (cd "$archives" && shasum -a 256 "$update" | cmp -s - "$update.sha256") ||
        stop 'Update-ZIP fehlt oder ist verändert.'
    ditto -x -k "$archives/$update" "$work/direct"
    check_tree "$work/direct"
    [[ -z $(find "$work/direct" -mindepth 1 -maxdepth 1 ! -name 'Whisperless.app' -print -quit) ]] ||
        stop 'Fremde Dateien im Update-ZIP.'
    codesign --verify --strict --deep "$work/direct/Whisperless.app"
    diff -qr "$app" "$work/direct/Whisperless.app" >/dev/null ||
        stop 'Das Update-ZIP weicht vom Release ab.'
fi
ditto -x -k "$package" "$work/installer"
bundle="Whisperless installieren.app"
installer="$work/installer/$bundle"
check_tree "$work/installer"
entries=("$work/installer"/*)
[[ ${#entries[@]} == 1 && ${entries[0]} == "$installer" && -d $installer &&
   -x $installer/Contents/MacOS/WhisperlessInstaller &&
   $(lipo -archs "$installer/Contents/MacOS/WhisperlessInstaller") == arm64 &&
   $(plutil -extract CFBundleIdentifier raw "$installer/Contents/Info.plist") == app.whisperless.installer &&
   $(plutil -extract CFBundleExecutable raw "$installer/Contents/Info.plist") == WhisperlessInstaller &&
   $(plutil -extract WhisperlessVersion raw "$installer/Contents/Info.plist") == "$version" ]] || stop 'Falscher Installer.'
codesign --verify --strict --deep "$installer"
diff -qr "$app" "$installer/Contents/Helpers/Whisperless.app" >/dev/null ||
    stop 'Die eingebettete App im Archiv weicht vom Release ab.'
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
for file in "$mountdir/.DS_Store" "$mountdir/.background.tiff" "$mountdir/.VolumeIcon.icns"; do
    [[ -s $file && -f $file && ! -L $file ]] || stop 'Die Finder-Darstellung ist unvollständig.'
done
cmp -s "$mountdir/.VolumeIcon.icns" "$app/Contents/Resources/Icon.icns" || stop 'Falsches Volume-Symbol.'
entries=("$mountdir"/*)
if [[ $mode == --local && ${#entries[@]} == 2 && -L $mountdir/Applications &&
      $(readlink "$mountdir/Applications") == /Applications && -d $mountdir/Whisperless.app ]]; then
    # Keep the previously built, classic local image verifiable.
    copy="$mountdir/Whisperless.app"
    /usr/bin/python3 -I -B scripts/verify-dmg.py "$mountdir" --classic || stop 'Die Finder-Darstellung ist ungültig.'
else
    [[ ${#entries[@]} == 1 && ${entries[0]} == "$mountdir/$bundle" ]] || stop 'Das Abbild enthält unerwartete Einträge.'
    check_tree "$mountdir/$bundle"
    [[ -x $mountdir/$bundle/Contents/MacOS/WhisperlessInstaller ]] || stop 'Der Installer ist nicht ausführbar.'
    codesign --verify --deep --strict "$mountdir/$bundle"
    diff -qr "$installer" "$mountdir/$bundle" >/dev/null || stop 'Installer-ZIP und Abbild enthalten verschiedene Installer.'
    copy="$mountdir/$bundle/Contents/Helpers/Whisperless.app"
    /usr/bin/python3 -I -B scripts/verify-dmg.py "$mountdir" || stop 'Die Finder-Darstellung ist ungültig.'
fi
check_tree "$copy"
diff -qr "$app" "$copy" >/dev/null || stop 'App und Installationsabbild weichen voneinander ab.'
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
[[ $(env -i "$app/Contents/Helpers/whisper-cli" --version) == 'whisper.cpp version: 1.9.6' ]] ||
    stop 'Falscher lokaler Sprachdienst.'
./scripts/dependency-report.py --notices
cmp -s target/dependency-notices.txt "$copy/Contents/Resources/ThirdPartyNotices.txt" ||
    stop 'Die Lizenzhinweise der Rust-Pakete passen nicht zum Build.'
[[ -x $copy/Contents/MacOS/Whisperless && $(lipo -archs "$copy/Contents/MacOS/Whisperless") == arm64 ]] ||
    stop 'Die Mac-App ist auf Apple Silicon nicht ausführbar.'
printf 'Paket geprüft · %s\n' "$expected"
cat "$image.build.txt"
