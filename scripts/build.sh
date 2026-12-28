#!/bin/bash
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }

mode=${1:-debug}
[[ $# -le 1 && ( $mode == debug || $mode == release ) ]] || stop 'Aufruf: ./scripts/build.sh [debug|release]'
[[ $(uname -sm) == 'Darwin arm64' ]] || stop 'Der Build braucht einen Mac mit Apple Silicon.'
source scripts/mac-signing.sh
mac_signing_init "$mode"
cargo="$HOME/.cargo/bin/cargo"
[[ -x "$cargo" ]] || stop 'Cargo fehlt in ~/.cargo/bin.'
[[ -f scripts/icon.swift ]] || stop 'scripts/icon.swift fehlt.'
export MACOSX_DEPLOYMENT_TARGET=14.0
out="$PWD/dist/$mode"
app="$out/Spokello.app"
[[ ! -L dist && ! -L $out && ! -L $app ]] || stop 'Das Buildziel ist ein symbolischer Link.'
if [[ -e $app ]]; then
    [[ -x "$app/Contents/MacOS/Spokello" && ! -L "$app/Contents/MacOS/Spokello" &&
       -f "$app/Contents/Resources/Build.txt" && ! -L "$app/Contents/Resources/Build.txt" &&
       $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.whisperless.macos &&
       $(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist") == Spokello &&
       $(head -n 1 "$app/Contents/Resources/Build.txt") == "Spokello $(plutil -extract WhisperlessVersion raw "$app/Contents/Info.plist") ($mode)" ]] ||
        stop 'Das Ziel enthält eine unbekannte App. Der bisherige Stand bleibt erhalten.'
fi

version=$(awk -F'"' '/^version[[:space:]]*=/ {print $2; exit}' crates/core/Cargo.toml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Die Paketversion ist ungültig.'
if [[ -n ${SPOKELLO_LOCAL_REVISION:-${WHISPERLESS_LOCAL_REVISION:-}} ]]; then
    export SPOKELLO_LOCAL_REVISION=${SPOKELLO_LOCAL_REVISION:-$WHISPERLESS_LOCAL_REVISION}
    [[ $SPOKELLO_LOCAL_REVISION =~ ^[1-9][0-9]{0,2}$ ]] || stop 'Die lokale Revision muss zwischen 1 und 999 liegen.'
    version="$version+local.$SPOKELLO_LOCAL_REVISION"
fi
stamp=$(/usr/bin/python3 -I scripts/mac-build-id.py)

mkdir -p "$out"
work=$(mktemp -d "$out/.build.XXXXXXXX")
cleanup() {
    if [[ -d "$work/previous.app" && ! -e $app ]]; then
        mv "$work/previous.app" "$app" || return 1
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
bundle="$work/Spokello.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp macOS/Resources/Info.plist "$bundle/Info.plist"
mkdir -p "$bundle/Resources/Providers"
install -m 644 macOS/Resources/Providers/*.svg macOS/Resources/Providers/LICENSE.txt "$bundle/Resources/Providers/"
mkdir -p "$bundle/Resources/Localization/Errors"
install -m 644 macOS/Resources/Localization/*.json "$bundle/Resources/Localization/"
install -m 644 locales/errors/*.json "$bundle/Resources/Localization/Errors/"
for directory in macOS/Resources/*.lproj; do
    mkdir -p "$bundle/Resources/${directory##*/}"
    install -m 644 "$directory/InfoPlist.strings" "$bundle/Resources/${directory##*/}/"
done
install -m 644 LICENSE "$bundle/Resources/Spokello-Lizenz.txt"
plutil -replace CFBundleShortVersionString -string "${version%%[-+]*}" "$bundle/Info.plist"
plutil -insert WhisperlessVersion -string "$version" "$bundle/Info.plist"
plutil -lint -s "$bundle/Info.plist"

args=(build --locked -p spokello-core -p spokello-library --target-dir "$PWD/target")
flags=(-Onone -g -D DEBUG)
if [[ $mode == release ]]; then
    args+=(--release)
    # The Apple linker also records object paths from the linked Rust archive.
    flags=(-O -whole-module-optimization -Xlinker -dead_strip -file-prefix-map "$HOME=~"
           -Xlinker -oso_prefix -Xlinker "$PWD/")
    # Cargo passes each encoded flag intact, even if the checkout contains spaces.
    # rustc applies the last matching prefix, so the most specific paths come last.
    cargo_home=${CARGO_HOME:-$HOME/.cargo}
    rustup_home=${RUSTUP_HOME:-$HOME/.rustup}
    if [[ -z ${CARGO_ENCODED_RUSTFLAGS+x} && -n ${RUSTFLAGS:-} ]]; then
        read -r -a inherited <<< "$RUSTFLAGS"
        CARGO_ENCODED_RUSTFLAGS=$(IFS=$'\x1f'; printf '%s' "${inherited[*]-}")
    fi
    for map in "$HOME=~" "$cargo_home=cargo" "$rustup_home=rustup" "$PWD=."; do
        CARGO_ENCODED_RUSTFLAGS+="${CARGO_ENCODED_RUSTFLAGS:+$'\x1f'}--remap-path-prefix=$map"
    done
    export CARGO_ENCODED_RUSTFLAGS
fi
"$cargo" "${args[@]}"
if [[ $mode == release ]]; then
    # Generate the notices before signing. No Python or Cargo is needed at runtime.
    ./scripts/dependency-report.py --notices
    install -m 644 target/dependency-notices.txt "$bundle/Resources/ThirdPartyNotices.txt"
fi
shopt -s nullglob
# Swift #filePath can retain absolute source arguments despite -file-prefix-map.
sources=(macOS/App/*.swift macOS/System/*.swift macOS/UI/*.swift scripts/installer-copy.swift)
xcrun swiftc -parse-as-library -swift-version 5 -module-name Spokello \
    -target arm64-apple-macosx14.0 -file-prefix-map "$PWD=." "${flags[@]}" \
    -import-objc-header macOS/Bridge.h "${sources[@]}" "target/$mode/libspokello_core.a" \
    -framework Security -framework SystemConfiguration -framework CoreFoundation -liconv -lz \
    -o "$bundle/MacOS/Spokello"
/usr/bin/swift scripts/icon.swift "$bundle/Resources/Icon.icns"
[[ -s "$bundle/Resources/Icon.icns" ]] || stop 'Das App-Symbol konnte nicht erstellt werden.'
{
    printf 'Spokello %s (%s)\n%s\nmacOS %s arm64, SDK %s\n' \
        "$version" "$mode" "$stamp" "$(sw_vers -productVersion)" "$(xcrun --sdk macosx --show-sdk-version)"
    "$HOME/.cargo/bin/rustc" --version
    xcrun swiftc --version 2>&1
} > "$bundle/Resources/Build.txt"

./scripts/build-local-whisper.sh "$bundle"
install -m 755 "target/$mode/spokello-mcp" "$bundle/Helpers/spokello-mcp"
[[ $(/usr/bin/python3 -I scripts/mac-build-id.py) == "$stamp" ]] || stop 'Quellstand während des Builds geändert.'
# The Whisper build already signed its temporary executable ad hoc for its version check.
if [[ $mac_identity != - ]]; then
    mac_sign "$bundle/Helpers/whisper-cli" app.whisperless.macos.whisper-cli
fi
mac_sign "$bundle/Helpers/spokello-mcp" app.whisperless.macos.spokello-mcp
mac_sign "$work/Spokello.app" app.whisperless.macos
mac_verify_app "$work/Spokello.app"
if [[ $mode == release ]]; then
    if [[ -d $app ]]; then mac_check_replacement "$app" "$work/Spokello.app"; fi
    # Inspect the final signed bundle. Never print matched strings from the binary.
    if LC_ALL=C /usr/bin/grep -aFrq -e "$HOME" -e "$PWD" -e "$cargo_home" -e "$rustup_home" \
        -e '/Users/' -e '/var/folders/' -- "$bundle"; then
        stop 'Das Release enthält einen lokalen Buildpfad. Die bisherige App bleibt erhalten.'
    elif [[ $? != 1 ]]; then
        stop 'Das Release konnte nicht auf lokale Buildpfade geprüft werden.'
    fi
fi
if [[ -e $app ]]; then mv "$app" "$work/previous.app"; fi
mv "$work/Spokello.app" "$app"
printf 'Spokello %s (%s)\n%s\n%s\n' "$version" "$mode" "$stamp" "$app"
