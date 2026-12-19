#!/bin/bash
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $# -le 1 && ${1:-release} == release ]] || stop 'Aufruf: ./scripts/package.sh release'

./scripts/build.sh release
app="$PWD/dist/release/Whisperless.app"
version=$(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist")
name="Whisperless-$version.dmg"
for path in "dist/$name" "dist/$name.sha256" "dist/$name.build.txt"; do
    [[ ! -L $path && ( ! -e $path || -f $path ) ]] || stop 'Unbekanntes Paket- oder Prüfsummenziel.'
done
if [[ -e dist/$name || -e dist/$name.sha256 || -e dist/$name.build.txt ]]; then
    [[ -f dist/$name && -f dist/$name.sha256 && -f dist/$name.build.txt &&
       $(head -n 1 "dist/$name.build.txt") == "Whisperless $version (release)" &&
       $(cd dist && shasum -a 256 "$name") == "$(cat "dist/$name.sha256")" ]] ||
        stop 'Vorhandenes Paket ist unvollständig oder verändert. Es wurde nicht ersetzt.'
fi

work=$(mktemp -d "$PWD/dist/.package.XXXXXXXX")
volume="$work/Whisperless"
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
hdiutil create -quiet -nospotlight -fs HFS+ -volname Whisperless -format UDRW \
    -srcfolder "$work/source" "$work/image.dmg"
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --nobrowse --mountPoint "$volume" "$work/image.dmg" >/dev/null
else
    hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$work/image.dmg"
fi
[[ $(readlink "$volume/Applications") == /Applications ]] || stop 'Der Programme-Link ist ungültig.'
codesign --verify --strict "$volume/Whisperless.app"
/usr/bin/swift scripts/dmg-art.swift "$volume"
xcrun SetFile -a C "$volume"
hdiutil detach "$volume" -quiet
hdiutil convert -quiet -format UDZO -o "$work/$name" "$work/image.dmg"
hdiutil verify -quiet "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
cp "$app/Contents/Resources/Build.txt" "$work/$name.build.txt"
mv "$work/$name" "$work/$name.sha256" "$work/$name.build.txt" dist/
printf 'Lokales Installationsabbild %s/dist/%s\n' "$PWD" "$name"
cat "dist/$name.sha256"
