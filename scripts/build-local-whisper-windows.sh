#!/bin/bash
set -euo pipefail
unset CDPATH
exec "$(cd -P -- "$(dirname -- "$0")" && pwd)/build-local-whisper-desktop.sh" windows "$@"
