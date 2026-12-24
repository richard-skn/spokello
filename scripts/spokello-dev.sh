#!/bin/bash
# Local Mac design target. The release signer, installer and updater never run here.
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello Dev: %s\n' "$1" >&2; exit 1; }
[[ $# -eq 0 || ( $# -eq 1 && $1 == --check ) ]] || stop 'Aufruf: ./scripts/spokello-dev.sh [--check]'
[[ $EUID != 0 && $HOME == /* && $HOME != / && $(uname -sm) == 'Darwin arm64' ]] ||
    stop 'Bitte auf einem Apple-Silicon-Mac ohne sudo starten.'
export MACOSX_DEPLOYMENT_TARGET=14.0
name='Spokello Dev'
id=app.whisperless.macos.dev
root="$HOME/Applications"
flags=(-D SPOKELLO_DEV)
if [[ ${1:-} == --check ]]; then
    root="$PWD/target"
    id="$id.check"
    flags+=(-D DEV_CHECK)
fi
[[ ! -L $root && ! -L target ]] || stop 'Unerwarteter Link im Bauziel.'
mkdir -p "$root"
app="$root/$name.app"
check_target() {
    if [[ -e $app || -L $app ]]; then
        [[ ! -L $app && -x "$app/Contents/MacOS/SpokelloDev" &&
            $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" &&
            $(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist") == SpokelloDev ]] &&
            codesign --verify --strict "$app" || stop 'Die vorhandene App bleibt erhalten. Unbekanntes Ziel.'
        if pgrep -x SpokelloDev >/dev/null; then stop 'Bitte zuerst nur Spokello Dev beenden.'; fi
    fi
}
if [[ $# == 0 ]]; then check_target; fi
work=$(mktemp -d "$root/.spokello-dev.XXXXXXXX")
cleanup() {
    if [[ -d "$work/previous.app" && ! -e $app ]]; then mv "$work/previous.app" "$app" || return 1; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
stage="$work/$name.app"
bundle="$stage/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources/Localization/Errors"
cp macOS/Resources/Info.plist "$bundle/Info.plist"
for key in CFBundleDisplayName CFBundleName; do plutil -replace "$key" -string "$name" "$bundle/Info.plist"; done
plutil -replace CFBundleExecutable -string SpokelloDev "$bundle/Info.plist"
plutil -replace CFBundleIdentifier -string "$id" "$bundle/Info.plist"
plutil -remove NSMicrophoneUsageDescription "$bundle/Info.plist"
plutil -remove NSAudioCaptureUsageDescription "$bundle/Info.plist"
plutil -lint -s "$bundle/Info.plist"
cp -R macOS/Resources/Providers "$bundle/Resources/"
# Merge preview copy into the dev bundle only. Keep the shipping catalogs untouched.
python3 - "$bundle/Resources/Localization" <<'PY'
import json, pathlib, sys

keys = None
for source in pathlib.Path("macOS/Resources/Localization").glob("*.json"):
    base = json.loads(source.read_text(encoding="utf-8"))
    extra = json.loads((pathlib.Path("macOS/Developer/Localization") / source.name).read_text(encoding="utf-8"))
    if keys is None:
        keys = set(extra)
    if set(extra) != keys or not all(isinstance(v, str) and v.strip() for v in extra.values()):
        raise SystemExit(f"Unvollständige Dev-Übersetzung: {source.name}")
    for key, value in extra.items():
        base.setdefault(key, value)
    (pathlib.Path(sys.argv[1]) / source.name).write_text(json.dumps(base, ensure_ascii=False), encoding="utf-8")
PY
install -m 644 locales/errors/*.json "$bundle/Resources/Localization/Errors/"
install -m 644 LICENSE "$bundle/Resources/Spokello-Lizenz.txt"
"$HOME/.cargo/bin/cargo" build --locked -p spokello-core --target-dir "$PWD/target"
sources=()
for file in macOS/App/*.swift; do
    case "$file" in macOS/App/Main.swift|macOS/App/StatusMenu.swift) continue ;; esac
    sources+=("$file")
done
xcrun swiftc -parse-as-library -swift-version 5 -module-name SpokelloDev -warnings-as-errors \
    -target arm64-apple-macosx14.0 -Onone -whole-module-optimization -num-threads 4 "${flags[@]}" \
    -import-objc-header macOS/Bridge.h "${sources[@]}" macOS/System/*.swift macOS/UI/*.swift \
    macOS/Developer/*.swift scripts/installer-copy.swift target/debug/libspokello_core.a \
    -framework Security -framework SystemConfiguration -framework CoreFoundation -liconv -lz \
    -o "$bundle/MacOS/SpokelloDev"
/usr/bin/swift scripts/icon.swift "$bundle/Resources/Icon.icns" --dev
codesign --force --sign - --timestamp=none "$stage"
codesign --verify --strict "$stage"
if [[ $# != 0 ]]; then
    "$bundle/MacOS/SpokelloDev" "$work/data"
    exit
fi
check_target
if [[ -d $app ]]; then mv "$app" "$work/previous.app"; fi
mv "$stage" "$app"
printf '%s\n' "$app"
open "$app"
