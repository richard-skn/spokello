#!/bin/bash
# Offline cross-build of the Linux or Windows x64 CPU helper on Apple Silicon.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }
[[ $(uname -sm) == 'Darwin arm64' ]] || stop 'Dieser Cross-Build benötigt einen Mac mit Apple Silicon.'
[[ $# == 2 ]] || stop 'Aufruf: ./scripts/build-local-whisper-desktop.sh linux|windows NEUER_AUSGABEORDNER'
platform=$1
shift
case "$platform" in
    linux) system=Linux; triple=x86_64-linux-musl; helper=whisper-cli; runtime=lib/libc/musl/COPYRIGHT; package=arch ;;
    windows) system=Windows; triple=x86_64-windows-gnu; helper=whisper-cli.exe; runtime=lib/libc/mingw/COPYING; package=windows ;;
    *) stop 'Unbekanntes Zielsystem.' ;;
esac
[[ ! -e $1 && ! -L $1 && -d $(dirname -- "$1") && ! -L $(dirname -- "$1") ]] ||
    stop 'Bitte einen neuen Ausgabeordner angeben.'
out="$(cd -P -- "$(dirname -- "$1")" && pwd)/$(basename -- "$1")"
root=$(cd -P -- "$(dirname -- "$0")/.." && pwd)
[[ ! -L $root/target ]] || stop 'Verlinktes Buildverzeichnis.'
work=$(mktemp -d "$(dirname -- "$out")/whisper-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir src zig home tmp helper

# Verify private copies before unpacking. Never execute the cached toolchain.
archive() {
    local source=$root/target/$1 expected=$2 limit=$3
    [[ -f $source && ! -L $source && ! -L $(dirname -- "$source") &&
       $(stat -f %z "$source") -le $limit ]] || stop "Fehlendes oder ungültiges Archiv: $1"
    cp "$source" archive.tar
    [[ $(shasum -a 256 < archive.tar) == "$expected  -" ]] || stop "Falsche SHA-256-Prüfsumme: $1"
    shift 3
    tar -xf archive.tar "$@"
    rm archive.tar
}
archive local-whisper/whisper.cpp-1.9.6.tar.gz \
    7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445 12000000 \
    -C src --strip-components=1
kit=cmake-4.5.1-macos-universal
archive "local-whisper/$kit.tar.gz" \
    e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d 92792874 \
    --strip-components=3 "$kit/CMake.app/Contents/bin/cmake" "$kit/CMake.app/Contents/share/cmake-4.5/Modules"
archive arch-cross/zig.tar.xz \
    75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d 64000000 \
    -C zig --strip-components=1

# Compile only, including CMake probes. Use Zig's bounded linker for the static C++ runtime.
for tool in cc c++ ar ranlib; do
    args=
    [[ $tool == c* ]] && args="-target $triple -c"
    printf '#!/bin/bash\nexec "$ZIG" %s %s "$@"\n' "$tool" "$args" > "bin/$tool"
    chmod 700 "bin/$tool"
done
cat > link.cmake <<'CMAKE'
set(CMAKE_CXX_LINK_EXECUTABLE "\"$ENV{ZIG}\" build-exe -j2 -O ReleaseFast -target $ENV{TRIPLE} -lc++ -fstrip -femit-bin=<TARGET> <OBJECTS> <LINK_LIBRARIES>")
set(CMAKE_CXX_USE_RESPONSE_FILE_FOR_OBJECTS OFF)
set(CMAKE_CXX_USE_RESPONSE_FILE_FOR_LIBRARIES OFF)
set(CMAKE_CXX_STANDARD_LIBRARIES_INIT "")
CMAKE
builder=(env -i PATH="$PATH" HOME="$work/home" TMPDIR="$work/tmp" GIT_CEILING_DIRECTORIES="$work"
    TRIPLE="$triple" ZIG="$work/zig/zig" ZIG_LOCAL_CACHE_DIR="$work/zlocal" ZIG_GLOBAL_CACHE_DIR="$work/zglobal" "$work/bin/cmake")
map="-ffile-prefix-map=\"$work\"=. -ffunction-sections -fdata-sections"
"${builder[@]}" -S src -B build -G 'Unix Makefiles' \
    -DCMAKE_SYSTEM_NAME="$system" -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DCMAKE_C_COMPILER="$work/bin/cc" -DCMAKE_CXX_COMPILER="$work/bin/c++" \
    -DCMAKE_AR="$work/bin/ar" -DCMAKE_RANLIB="$work/bin/ranlib" -DCMAKE_RC_COMPILER=/usr/bin/false \
    -DCMAKE_USER_MAKE_RULES_OVERRIDE_CXX="$work/link.cmake" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="$map" -DCMAKE_CXX_FLAGS="$map" \
    -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_IS_DEV=OFF -DWHISPER_USE_SYSTEM_GGML=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_CURL=OFF \
    -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF -DGGML_BACKEND_DL=OFF \
    -DGGML_METAL=OFF -DGGML_BLAS=OFF -DGGML_SSE42=OFF -DGGML_AVX=OFF -DGGML_AVX2=OFF \
    -DGGML_BMI2=OFF -DGGML_FMA=OFF -DGGML_F16C=OFF \
    -DCMAKE_DISABLE_FIND_PACKAGE_Git=ON -DGIT_EXECUTABLE=OFF -DGIT_EXE=OFF \
    -DGGML_BUILD_COMMIT=96ec4d9 -DWHISPER_BUILD_COMMIT=96ec4d9
"${builder[@]}" --build build --target whisper-cli --parallel 2

cp "build/bin/$helper" helper/
{
    printf 'whisper.cpp 1.9.6 + ggml\nhttps://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6\n\n'
    cat src/LICENSE
    printf '\nYaRN (ggml, CPU)\nCopyright (c) 2023 Jeffrey Quesnelle and Bowen Peng\n'
    printf '\nWhisper models (optional)\nhttps://huggingface.co/ggerganov/whisper.cpp\nCopyright (c) 2022 OpenAI\n\n'
    sed -n '/^Permission is hereby granted/,$p' src/LICENSE
    printf '\nminiaudio\n'
    sed -n '/^ALTERNATIVE 2 - MIT No Attribution/,/^\*\// { /^\*\//d; p; }' src/examples/miniaudio.h
    printf '\nstb_vorbis\n'
    sed -n '/^ALTERNATIVE A - MIT License/,/^---/ { /^---/d; p; }' src/examples/stb_vorbis.c
    for file in LICENSE "$runtime" lib/{libcxx,libcxxabi,libunwind}/LICENSE.TXT; do
        printf '\n--- Zig 0.17.1 / %s ---\n' "$file"
        cat "zig/$file"
    done
} > helper/WhisperNotices.txt
(cd helper && shasum -a 256 "$helper" WhisperNotices.txt > SHA256SUMS)
python3 -I - "$root/scripts/package-desktop-$package.py" <<'PY'
from pathlib import Path
import runpy
import sys
runpy.run_path(sys.argv[1])["local_whisper"](Path("helper"))
PY
mkdir "$out"
cp helper/* "$out/"
cat "$out/SHA256SUMS"
