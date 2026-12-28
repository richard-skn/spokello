#!/bin/bash
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }
mode=${1:-release}
[[ $# -le 1 && ( $mode == release || $mode == --repack || $mode == --local-repack ) ]] ||
    stop 'Aufruf: ./scripts/package.sh [release|--repack|--local-repack]'
out="$PWD/dist"
archives="$out/installer"
case $mode in
    --local-repack) archives="$archives/local"; out=$archives ;;
    --repack) out=$archives ;;
    # The signed app is also installed in /Applications on shared Macs.
    release) (umask 022; ./scripts/build.sh release) ;;
esac
[[ ! -L dist && ! -L dist/release && ! -L dist/installer && ! -L $archives ]] || stop 'Ungültiger Paketordner.'
source scripts/mac-signing.sh
mac_signing_init release
app="$PWD/dist/release/Spokello.app"
[[ -d $app && ! -L $app ]] && invalid=$(find "$app" ! -type d ! -type f -print -quit) && [[ -z $invalid ]] ||
    stop 'Die Release-App fehlt oder enthält ungültige Dateien.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Paketversion.'
if [[ $mode == --repack ]]; then
    revision=$(git rev-parse --verify "v$version^{commit}") || stop 'Der Versions-Tag fehlt.'
    stamp=$(sed -n '2p' "$app/Contents/Resources/Build.txt")
    [[ $stamp == "Commit $revision" || ( $(git rev-parse --verify HEAD) == "$revision" &&
       -z $(git --no-optional-locks status --porcelain) && $stamp == "$(/usr/bin/python3 -I scripts/mac-build-id.py)" ) ]] ||
        stop 'Die App gehört nicht zu diesem Tag.'
elif [[ $mode == --local-repack ]]; then
    revision=$(git rev-parse --verify HEAD) || stop 'Kein passender Git-Stand.'
    [[ $(awk -F'"' '/^version[[:space:]]*=/ {print $2; exit}' crates/core/Cargo.toml) == "$version" &&
       $(sed -n '2p' "$app/Contents/Resources/Build.txt") == "$(/usr/bin/python3 -I scripts/mac-build-id.py)" ]] ||
        stop 'Der lokale Build passt nicht zur Projektversion oder zum Git-Stand.'
    printf '%s\n' 'Lokales Paket aus der vorhandenen Release-App mit unveröffentlichten Änderungen.'
fi
name="Spokello-$version.dmg"
check_unmounted() {
    [[ -e $out/$name ]] || return 0
    hdiutil info -plist | /usr/bin/python3 -c '
import plistlib, sys
images = plistlib.loads(sys.stdin.buffer.read())["images"]
sys.exit(any(image.get("image-path") == sys.argv[1] for image in images))
' "$out/$name" || stop 'Das Zielabbild ist eingehängt oder sein Status ist unklar. Es wurde nicht ersetzt.'
}
for path in "$out/$name" "$out/$name.sha256" "$out/$name.build.txt"; do
    [[ ! -L $path && ( ! -e $path || -f $path ) ]] || stop 'Unbekanntes Paket- oder Prüfsummenziel.'
done
if [[ -e $out/$name || -e $out/$name.sha256 || -e $out/$name.build.txt ]]; then
    check_unmounted
    [[ -f $out/$name && -f $out/$name.sha256 && -f $out/$name.build.txt &&
       $(head -n 1 "$out/$name.build.txt") == "Spokello $version (release)" &&
       $(cd "$out" && shasum -a 256 "$name") == "$(cat "$out/$name.sha256")" ]] ||
        stop 'Vorhandenes Paket ist unvollständig oder verändert. Es wurde nicht ersetzt.'
fi

if [[ $mode == --local-repack ]]; then
    ./scripts/package-installer.sh --local-repack
else
    ./scripts/package-installer.sh
fi
zip="Spokello-$version-Installer.zip"
[[ -f $archives/$zip && ! -L $archives/$zip && -f $archives/$zip.sha256 && ! -L $archives/$zip.sha256 ]] &&
    (cd "$archives" && shasum -a 256 "$zip" | cmp -s - "$zip.sha256") ||
    stop 'Installer-ZIP fehlt oder ist verändert.'
work=$(mktemp -d "$PWD/dist/.package.XXXXXXXX")
volume="$work/Spokello Setup"
mounted=0
cleanup() {
    if [[ $mounted == 1 ]]; then hdiutil detach "$volume" -quiet || return 1; fi
    # An interrupted attach may have mounted the image before returning.
    [[ ! -d $volume ]] || rmdir "$volume" || return 1
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
bundle="Spokello installieren.app"
ditto -x -k "$archives/$zip" "$work/source"
installer="$work/source/$bundle"
entries=("$work/source"/*)
[[ ${#entries[@]} == 1 && ${entries[0]} == "$installer" && -d $installer ]] &&
    invalid=$(find "$work/source" ! -type d ! -type f -print -quit) && [[ -z $invalid ]] ||
    stop 'Das Archiv enthält keinen eindeutigen Installer.'
mac_verify_signature "$installer" app.whisperless.installer
diff -qr "$app" "$installer/Contents/Helpers/Spokello.app" >/dev/null ||
    stop 'Die eingebettete App weicht vom Release ab.'
cp "$app/Contents/Resources/Icon.icns" "$work/source/.VolumeIcon.icns"

# The Finder background alias must refer to the file on the actual volume.
hdiutil create -quiet -nospotlight -fs HFS+ -volname "Spokello Setup" -format UDRW \
    -srcfolder "$work/source" "$work/image.dmg"
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --nobrowse --mountPoint "$volume" "$work/image.dmg" >/dev/null
else
    hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$work/image.dmg"
fi
mounted=1
codesign --verify --deep --strict "$volume/$bundle"
diff -qr "$installer" "$volume/$bundle" >/dev/null || stop 'Das Abbild enthält einen abweichenden Installer.'
cat scripts/installer-art.swift scripts/dmg-art.swift | /usr/bin/swift - "$volume"
xcrun SetFile -a C "$volume"
hdiutil detach "$volume" -quiet
mounted=0
hdiutil convert -quiet -format UDZO -o "$work/$name" "$work/image.dmg"
mac_sign "$work/$name" app.whisperless.installer.dmg
mac_verify_signature "$work/$name" app.whisperless.installer.dmg
hdiutil verify -quiet "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
cp "$app/Contents/Resources/Build.txt" "$work/$name.build.txt"
check_unmounted
mv "$work/$name" "$work/$name.sha256" "$work/$name.build.txt" "$out/"
printf 'Lokales Installationsabbild %s/%s\n' "$out" "$name"
cat "$out/$name.sha256"
