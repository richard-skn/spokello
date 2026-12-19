#!/bin/bash
set -euo pipefail
unset CDPATH
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }

mode=${1:-debug}
[[ $# -le 1 && ( $mode == debug || $mode == release ) ]] || stop 'Aufruf: ./scripts/build.sh [debug|release]'
[[ $(uname -sm) == 'Darwin arm64' ]] || stop 'Der Build braucht einen Mac mit Apple Silicon.'
cargo="$HOME/.cargo/bin/cargo"
[[ -x "$cargo" ]] || stop 'Cargo fehlt in ~/.cargo/bin.'
[[ -f scripts/icon.swift ]] || stop 'scripts/icon.swift fehlt.'
export MACOSX_DEPLOYMENT_TARGET=14.0
out="$PWD/dist/$mode"
app="$out/Whisperless.app"
[[ ! -L dist && ! -L $out && ! -L $app ]] || stop 'Das Buildziel ist ein symbolischer Link.'
if [[ -e $app ]]; then
    [[ -f "$app/Contents/Resources/Build.txt" &&
       $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == app.whisperless.macos ]] ||
        stop 'Das Ziel enthält eine unbekannte App. Der bisherige Stand bleibt erhalten.'
fi

version=$(awk -F'"' '/^version[[:space:]]*=/ {print $2; exit}' crates/core/Cargo.toml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9a-zA-Z.+-]+)?$ ]] || stop 'Die Paketversion ist ungültig.'
commit='unbekannt'
if [[ $(git rev-parse --show-toplevel 2>/dev/null || true) == "$PWD" ]] &&
   revision=$(git rev-parse --verify HEAD 2>/dev/null); then
    commit=$revision
    if ! changes=$(git --no-optional-locks status --porcelain); then
        commit+=' (Arbeitsstand ungeprüft)'
    elif [[ -n $changes ]]; then
        commit+=' (mit lokalen Änderungen)'
    fi
fi

mkdir -p "$out"
work=$(mktemp -d "$out/.build.XXXXXXXX")
cleanup() {
    if [[ -d "$work/previous.app" && ! -e $app ]]; then
        mv "$work/previous.app" "$app" || return 1
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
bundle="$work/Whisperless.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp macOS/Resources/Info.plist "$bundle/Info.plist"
plutil -replace CFBundleShortVersionString -string "${version%%[-+]*}" "$bundle/Info.plist"
plutil -insert WhisperlessVersion -string "$version" "$bundle/Info.plist"
plutil -lint -s "$bundle/Info.plist"

args=(build --locked -p whisperless-core --target-dir "$PWD/target")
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
xcrun swiftc -parse-as-library -swift-version 5 -module-name Whisperless \
    -target arm64-apple-macosx14.0 -file-prefix-map "$PWD=." "${flags[@]}" \
    -import-objc-header macOS/Bridge.h "${sources[@]}" "target/$mode/libwhisperless_core.a" \
    -framework Security -framework SystemConfiguration -framework CoreFoundation -liconv -lz \
    -o "$bundle/MacOS/Whisperless"
/usr/bin/swift scripts/icon.swift "$bundle/Resources/Icon.icns"
[[ -s "$bundle/Resources/Icon.icns" ]] || stop 'Das App-Symbol konnte nicht erstellt werden.'
{
    printf 'Whisperless %s (%s)\nCommit %s\nmacOS %s arm64, SDK %s\n' \
        "$version" "$mode" "$commit" "$(sw_vers -productVersion)" "$(xcrun --sdk macosx --show-sdk-version)"
    "$HOME/.cargo/bin/rustc" --version
    xcrun swiftc --version 2>&1
} > "$bundle/Resources/Build.txt"

./scripts/build-local-whisper.sh "$bundle"
codesign --force --sign - --timestamp=none "$work/Whisperless.app"
codesign --verify --strict "$work/Whisperless.app"
if [[ $mode == release ]]; then
    # Inspect the final signed bundle. Never print matched strings from the binary.
    if LC_ALL=C /usr/bin/grep -aFrq -e "$HOME" -e "$PWD" -e "$cargo_home" -e "$rustup_home" \
        -e '/Users/' -e '/var/folders/' -- "$bundle"; then
        stop 'Das Release enthält einen lokalen Buildpfad. Die bisherige App bleibt erhalten.'
    elif [[ $? != 1 ]]; then
        stop 'Das Release konnte nicht auf lokale Buildpfade geprüft werden.'
    fi
fi
if [[ -e $app ]]; then mv "$app" "$work/previous.app"; fi
mv "$work/Whisperless.app" "$app"
printf 'Whisperless %s (%s)\nCommit %s\n%s\n' "$version" "$mode" "$commit" "$app"
