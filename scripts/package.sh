#!/bin/bash
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# -le 1 && ( ${1:-release} == release || ${1:-} == --repack ) ]] || stop 'Aufruf: ./scripts/package.sh [release|--repack]'
out="$PWD/dist"
if [[ ${1:-} == --repack ]]; then
    out="$out/installer"
else
    ./scripts/build.sh release
fi
[[ ! -L dist && ! -L dist/release && ! -L $out ]] || stop 'Ungültiger Paketordner.'
app="$PWD/dist/release/Whisperless.app"
[[ -d $app && ! -L $app ]] || stop 'Die Release-App fehlt.'
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Ungültige Paketversion.'
if [[ ${1:-} == --repack ]]; then
    revision=$(git rev-parse --verify "v$version^{commit}") || stop 'Der Versions-Tag fehlt.'
    grep -Fxq "Commit $revision" "$app/Contents/Resources/Build.txt" || stop 'Die App gehört nicht zu diesem Tag.'
fi
name="Whisperless-$version.dmg"
for path in "$out/$name" "$out/$name.sha256" "$out/$name.build.txt"; do
    [[ ! -L $path && ( ! -e $path || -f $path ) ]] || stop 'Unbekanntes Paket- oder Prüfsummenziel.'
done
if [[ -e $out/$name || -e $out/$name.sha256 || -e $out/$name.build.txt ]]; then
    [[ -f $out/$name && -f $out/$name.sha256 && -f $out/$name.build.txt &&
       $(head -n 1 "$out/$name.build.txt") == "Whisperless $version (release)" &&
       $(cd "$out" && shasum -a 256 "$name") == "$(cat "$out/$name.sha256")" ]] ||
        stop 'Vorhandenes Paket ist unvollständig oder verändert. Es wurde nicht ersetzt.'
fi

./scripts/package-installer.sh
work=$(mktemp -d "$PWD/dist/.package.XXXXXXXX")
volume="$work/Whisperless Setup"
cleanup() {
    if [[ -d $volume ]]; then
        if [[ -d $volume/Whisperless.app ]]; then hdiutil detach "$volume" -quiet || return 1; fi
        [[ ! -d $volume ]] || rmdir "$volume" || return 1
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
mkdir "$work/source"
ditto --norsrc --noextattr --noacl "$app" "$work/source/Whisperless.app"
ln -s /Applications "$work/source/Applications"
cp "$app/Contents/Resources/Icon.icns" "$work/source/.VolumeIcon.icns"

# The Finder background alias must refer to the file on the actual volume.
hdiutil create -quiet -nospotlight -fs HFS+ -volname "Whisperless Setup" -format UDRW \
    -srcfolder "$work/source" "$work/image.dmg"
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --nobrowse --mountPoint "$volume" "$work/image.dmg" >/dev/null
else
    hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$work/image.dmg"
fi
[[ $(readlink "$volume/Applications") == /Applications ]] || stop 'Der Programme-Link ist ungültig.'
codesign --verify --strict "$volume/Whisperless.app"
cat scripts/installer-art.swift scripts/dmg-art.swift | /usr/bin/swift - "$volume"
xcrun SetFile -a C "$volume"
hdiutil detach "$volume" -quiet
hdiutil convert -quiet -format UDZO -o "$work/$name" "$work/image.dmg"
hdiutil verify -quiet "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
cp "$app/Contents/Resources/Build.txt" "$work/$name.build.txt"
mv "$work/$name" "$work/$name.sha256" "$work/$name.build.txt" "$out/"
printf 'Lokales Installationsabbild %s/%s\n' "$out" "$name"
cat "$out/$name.sha256"
