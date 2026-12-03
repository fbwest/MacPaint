#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/paintmac-clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swift run --disable-sandbox --manifest-cache local --cache-path .build/cache --config-path .build/config --security-path .build/security PaintCoreChecks
