#!/bin/bash
# Build one self-contained arm64 helper for a NEW app bundle. Never execute a cached binary.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd -P -- "$(dirname "$0")/.."
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }

[[ $(uname -sm) == 'Darwin arm64' ]] || stop 'Lokales Whisper benötigt einen Mac mit Apple Silicon.'
[[ $# == 1 && $1 == /*.app/Contents ]] ||
    stop 'Aufruf: ./scripts/build-local-whisper.sh "$bundle" mit dem absoluten Contents-Pfad der neuen App.'
bundle=$1
helper="$bundle/Helpers/whisper-cli"
notices="$bundle/Resources/WhisperNotices.txt"
[[ -d $bundle/Resources && ! -L ${bundle%/*} && ! -L $bundle && ! -L $bundle/Resources &&
   ! -L $bundle/Helpers && ! -e $helper && ! -L $helper && ! -e $notices && ! -L $notices ]] ||
    stop 'Bitte nur ein neues App-Paket ohne vorhandene Whisper-Dateien verwenden.'

cache="$PWD/target/local-whisper"
[[ ! -L target && ! -L $cache ]] || stop 'Das Buildverzeichnis ist ein symbolischer Link.'
umask 077
mkdir -p "$cache"
work=$(mktemp -d "$cache/build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/home" "$work/tmp" "$work/src"

# Only archives with a fixed digest are kept for subsequent offline builds.
archive() {
    local name=$1 url=$2 sha=$3 limit=$4
    [[ ! -L $cache/$name ]] || stop 'Das Quellarchiv ist ein symbolischer Link.'
    if [[ -f $cache/$name ]]; then
        cp "$cache/$name" "$work/$name"
    else
        printf 'Lade %s …\n' "$name"
        curl -q --fail --silent --show-error --location --max-redirs 4 \
            --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 360 \
            --max-filesize "$limit" --output "$work/$name" "$url"
    fi
    [[ $(shasum -a 256 < "$work/$name") == "$sha  -" ]] ||
        stop "Falsche SHA-256-Prüfsumme für $name. Bitte das Archiv in target/local-whisper prüfen."
    if [[ ! -e $cache/$name ]]; then
        ln "$work/$name" "$cache/$name" || [[ -f $cache/$name ]]
    fi
}

src=whisper.cpp-1.9.6.tar.gz
kit=cmake-4.5.1-macos-universal.tar.gz
archive "$src" https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.9.6 \
    7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445 12000000
archive "$kit" "https://github.com/Kitware/CMake/releases/download/v4.5.1/$kit" \
    e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d 92792874
tar -xzf "$work/$src" -C "$work/src" --strip-components=1
tar -xzf "$work/$kit" -C "$work" --strip-components=1
cmake="$work/CMake.app/Contents/bin/cmake"
# Ignore ambient compiler flags, package registries, the outer Git checkout and Homebrew.
builder=(env -i PATH="$PATH" HOME="$work/home" TMPDIR="$work/tmp" GIT_CEILING_DIRECTORIES="$work"
    SDKROOT="$(xcrun --sdk macosx --show-sdk-path)" MACOSX_DEPLOYMENT_TARGET=14.0 "$cmake")
map="-ffile-prefix-map=\"$work\"=."
"${builder[@]}" -S "$work/src" -B "$work/build" -G 'Unix Makefiles' \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_SKIP_RPATH=ON \
    -DCMAKE_C_FLAGS="$map" -DCMAKE_CXX_FLAGS="$map" -DCMAKE_EXE_LINKER_FLAGS='-Wl,-dead_strip,-S' \
    -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_IS_DEV=OFF -DWHISPER_USE_SYSTEM_GGML=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_CURL=OFF \
    -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF -DGGML_BACKEND_DL=OFF \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_BLAS_VENDOR=Apple \
    -DCMAKE_DISABLE_FIND_PACKAGE_Git=ON -DGIT_EXECUTABLE=OFF -DGIT_EXE=OFF \
    -DGGML_BUILD_COMMIT=96ec4d9 -DWHISPER_BUILD_COMMIT=96ec4d9
"${builder[@]}" --build "$work/build" --target whisper-cli --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-4}"

cli="$work/build/bin/whisper-cli"
[[ $(lipo -archs "$cli") == arm64 ]] || stop 'Falsche Architektur des Whisper-Helfers.'
otool -L "$cli" | awk 'NR > 1 && $1 !~ /^\/(System\/Library|usr\/lib)\// {exit 1}' ||
    stop 'Der Whisper-Helfer verweist auf zusätzliche Bibliotheken.'
if LC_ALL=C grep -aFq -e "$PWD" -e '/Users/' -e '/var/folders/' -e '/opt/homebrew/' -- "$cli"; then
    stop 'Der Whisper-Helfer enthält einen lokalen Buildpfad.'
elif [[ $? != 1 ]]; then
    stop 'Der Whisper-Helfer konnte nicht auf lokale Buildpfade geprüft werden.'
fi
codesign --force --sign - --timestamp=none "$cli"
codesign --verify --strict "$cli"
[[ $(env -i "$cli" --version) == 'whisper.cpp version: 1.9.6' ]] ||
    stop 'Der Whisper-Helfer hat die Versionsprüfung nicht bestanden.'

# Use the licenses that arrived with the checked source. The models are a separate download.
{
    printf 'whisper.cpp 1.9.6 + ggml\nhttps://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6\n\n'
    cat "$work/src/LICENSE"
    printf '\nYaRN (ggml, CPU and Metal)\nCopyright (c) 2023 Jeffrey Quesnelle and Bowen Peng\n'
    printf '\nWhisper models (optional)\nhttps://huggingface.co/ggerganov/whisper.cpp\nCopyright (c) 2022 OpenAI\n\n'
    sed -n '/^Permission is hereby granted/,$p' "$work/src/LICENSE"
    printf '\nminiaudio\n'
    sed -n '/^ALTERNATIVE 2 - MIT No Attribution/,/^\*\// { /^\*\//d; p; }' "$work/src/examples/miniaudio.h"
    printf '\nstb_vorbis\n'
    sed -n '/^ALTERNATIVE A - MIT License/,/^---/ { /^---/d; p; }' "$work/src/examples/stb_vorbis.c"
} > "$work/notices"
grep -q 'David Reid' "$work/notices" && grep -q 'Sean Barrett' "$work/notices" ||
    stop 'Die Whisper-Lizenzhinweise sind unvollständig.'
install -d -m 755 "$bundle/Helpers"
install -m 755 "$cli" "$helper"
install -m 644 "$work/notices" "$notices"
codesign --verify --strict "$helper"
