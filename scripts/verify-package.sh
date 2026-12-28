#!/bin/bash
# Reopen only this checkout's locally built DMG. No installation or permission changes.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }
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
app="$PWD/dist/release/Spokello.app"
check_tree "$app"
source scripts/mac-signing.sh
mac_signing_init verify
mac_verify_app "$app"
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Version.'
name="Spokello-$version.dmg"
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
[[ $(head -n 1 "$image.build.txt") == "Spokello $version (release)" &&
   $(sed -n '2p' "$image.build.txt") == "$stamp" ]] || stop 'Die App stammt nicht aus dem erwarteten Git-Stand.'
hdiutil verify -quiet "$image"
mac_verify_signature "$image" app.whisperless.installer.dmg

zip="Spokello-$version-Installer.zip"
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
update="Spokello-$version-macos-arm64.zip"
[[ -f $archives/$update && ! -L $archives/$update && -f $archives/$update.sha256 &&
    ! -L $archives/$update.sha256 ]] &&
    (cd "$archives" && shasum -a 256 "$update" | cmp -s - "$update.sha256") ||
    stop 'Update-ZIP fehlt oder ist verändert.'
# Inspect the modes in the archives, independent of the verifier's own umask.
/usr/bin/python3 -IB - "$archives/$update" "$package" <<'PY'
import sys, zipfile

for path in sys.argv[1:]:
    with zipfile.ZipFile(path) as archive:
        for item in archive.infolist():
            executable = "/MacOS/" in item.filename or item.filename.endswith(
                ("/Helpers/whisper-cli", "/Helpers/spokello-mcp"))
            expected = 0o755 if item.is_dir() or executable else 0o644
            if (item.external_attr >> 16) & 0o7777 != expected:
                sys.exit("Spokello: Zugriffsrechte der verpackten App prüfen.")
PY
ditto -x -k "$archives/$update" "$work/direct"
check_tree "$work/direct"
[[ -z $(find "$work/direct" -mindepth 1 -maxdepth 1 ! -name 'Spokello.app' -print -quit) ]] ||
    stop 'Fremde Dateien im Update-ZIP.'
codesign --verify --strict --deep "$work/direct/Spokello.app"
diff -qr "$app" "$work/direct/Spokello.app" >/dev/null ||
    stop 'Das Update-ZIP weicht vom Release ab.'
ditto -x -k "$package" "$work/installer"
bundle="Spokello installieren.app"
installer="$work/installer/$bundle"
check_tree "$work/installer"
entries=("$work/installer"/*)
[[ ${#entries[@]} == 1 && ${entries[0]} == "$installer" && -d $installer &&
   -x $installer/Contents/MacOS/SpokelloInstaller &&
   $(lipo -archs "$installer/Contents/MacOS/SpokelloInstaller") == arm64 &&
   $(plutil -extract CFBundleIdentifier raw "$installer/Contents/Info.plist") == app.whisperless.installer &&
   $(plutil -extract CFBundleExecutable raw "$installer/Contents/Info.plist") == SpokelloInstaller &&
   $(plutil -extract WhisperlessVersion raw "$installer/Contents/Info.plist") == "$version" ]] || stop 'Falscher Installer.'
mac_verify_signature "$installer" app.whisperless.installer
diff -qr "$app" "$installer/Contents/Helpers/Spokello.app" >/dev/null ||
    stop 'Die eingebettete App im Archiv weicht vom Release ab.'
if [[ -f $app/Contents/Resources/Localization/en.json ]]; then
    for directory in "$app"/Contents/Resources/*.lproj; do
        locale=${directory##*/}
        title="Spokello installieren"
        if [[ $locale != de.lproj ]]; then
            title=$(plutil -extract "$title" raw "scripts/installer-locales/${locale%.lproj}.json")
        fi
        strings="$installer/Contents/Resources/$locale/InfoPlist.strings"
        [[ -n $title && $(plutil -extract CFBundleName raw "$strings") == "$title" &&
           $(plutil -extract CFBundleDisplayName raw "$strings") == "$title" ]] ||
            stop "Der Installername für $locale fehlt oder weicht ab."
    done
fi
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
      $(readlink "$mountdir/Applications") == /Applications && -d $mountdir/Spokello.app ]]; then
    # Keep the previously built, classic local image verifiable.
    copy="$mountdir/Spokello.app"
    /usr/bin/python3 -I -B scripts/verify-dmg.py "$mountdir" --classic || stop 'Die Finder-Darstellung ist ungültig.'
else
    [[ ${#entries[@]} == 1 && ${entries[0]} == "$mountdir/$bundle" ]] || stop 'Das Abbild enthält unerwartete Einträge.'
    check_tree "$mountdir/$bundle"
    [[ -x $mountdir/$bundle/Contents/MacOS/SpokelloInstaller ]] || stop 'Der Installer ist nicht ausführbar.'
    codesign --verify --deep --strict "$mountdir/$bundle"
    diff -qr "$installer" "$mountdir/$bundle" >/dev/null || stop 'Installer-ZIP und Abbild enthalten verschiedene Installer.'
    copy="$mountdir/$bundle/Contents/Helpers/Spokello.app"
    /usr/bin/python3 -I -B scripts/verify-dmg.py "$mountdir" || stop 'Die Finder-Darstellung ist ungültig.'
fi
check_tree "$copy"
diff -qr "$app" "$copy" >/dev/null || stop 'App und Installationsabbild weichen voneinander ab.'
[[ $(plutil -extract CFBundleIdentifier raw "$copy/Contents/Info.plist") == app.whisperless.macos &&
   $(plutil -extract CFBundleExecutable raw "$copy/Contents/Info.plist") == Spokello &&
   $(plutil -extract CFBundleName raw "$copy/Contents/Info.plist") == Spokello &&
   $(plutil -extract CFBundleDisplayName raw "$copy/Contents/Info.plist") == Spokello ]] ||
   stop 'Falsche App-Kennung oder falscher App-Name.'
build=$(plutil -extract CFBundleVersion raw "$copy/Contents/Info.plist")
[[ $build =~ ^[1-9][0-9]+$ && $build == "$(plutil -extract CFBundleVersion raw macOS/Resources/Info.plist)" &&
   $build == "$(plutil -extract CFBundleVersion raw "$installer/Contents/Info.plist")" &&
   $(plutil -extract CFBundleShortVersionString raw "$copy/Contents/Info.plist") == "${version%%[-+]*}" ]] ||
   stop 'Versionsangaben der Mac-App passen nicht zum Quellstand.'
printf 'Mac-App %s · Build %s\n' "$version" "$build"
codesign --verify --deep --strict "$copy"
helper="$copy/Contents/Helpers/whisper-cli"
[[ -x $helper && ! -L $helper && -s $copy/Contents/Resources/WhisperNotices.txt &&
   $(lipo -archs "$helper") == arm64 ]] || stop 'Der lokale Sprachdienst oder die Lizenzhinweise fehlen.'
codesign --verify --strict "$helper"
mcp="$copy/Contents/Helpers/spokello-mcp"
[[ -x $mcp && ! -L $mcp && $(lipo -archs "$mcp") == arm64 ]] ||
    stop 'Der lokale MCP-Server fehlt oder hat die falsche Architektur.'
codesign --verify --strict "$mcp"
[[ $(env -i "$app/Contents/Helpers/whisper-cli" --version) == 'whisper.cpp version: 1.9.6' ]] ||
    stop 'Falscher lokaler Sprachdienst.'
./scripts/dependency-report.py --notices
cmp -s target/dependency-notices.txt "$copy/Contents/Resources/ThirdPartyNotices.txt" ||
    stop 'Die Lizenzhinweise der Rust-Pakete passen nicht zum Build.'
[[ -x $copy/Contents/MacOS/Spokello && $(lipo -archs "$copy/Contents/MacOS/Spokello") == arm64 ]] ||
    stop 'Die Mac-App ist auf Apple Silicon nicht ausführbar.'
printf 'Paket geprüft · %s\n' "$expected"
cat "$image.build.txt"
