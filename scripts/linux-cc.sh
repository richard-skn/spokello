#!/bin/bash
# Zig uses its own target spelling. Keep rustc's other flags except ld's obsolete -O1.
set -eu
unset MACOSX_DEPLOYMENT_TARGET SDKROOT
args=()
fix_a53=0
for arg in "$@"; do
    if [[ $arg == -Wl,--fix-cortex-a53-843419 ]]; then
        fix_a53=1
    elif [[ $arg != "--target=$LINUX_RUST_TARGET" && $arg != -Wl,-O1 ]]; then
        args+=("$arg")
    fi
done
if [[ $fix_a53 == 1 ]]; then
    exec "$(dirname "$0")/linux-aarch64-link.py" "${args[@]}"
fi
exec "$LINUX_ZIG" cc -target "$LINUX_ZIG_TARGET" "${args[@]}"
