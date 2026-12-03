#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/paintmac-clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
BUILD_HELP="$(swift build --help)"
if [[ "$BUILD_HELP" == *"--debug-info-format"* ]]; then
  DEBUG_FLAGS=(--debug-info-format none)
else
  DEBUG_FLAGS=(-debug-info-format none)
fi
swift build -c release --product PaintMac --arch arm64 "${DEBUG_FLAGS[@]}" --disable-sandbox --manifest-cache local --cache-path .build/cache --config-path .build/config --security-path .build/security
BIN_DIR="$(swift build -c release --arch arm64 "${DEBUG_FLAGS[@]}" --disable-sandbox --manifest-cache local --cache-path .build/cache --config-path .build/config --security-path .build/security --show-bin-path)"
APP="$PWD/dist/Paint.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/PaintMac" "$APP/Contents/MacOS/PaintMac"
cp Resources/Info.plist "$APP/Contents/Info.plist"
swift Scripts/MakeIcon.swift "$APP/Contents/Resources"
if [[ -f Samples/Alpine.paintmac ]]; then
  cp Samples/Alpine.paintmac "$APP/Contents/Resources/Alpine.paintmac"
fi
codesign --force --deep --sign - "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$PWD/dist/Paint-Apple-Silicon.zip"
print "Built: $APP"
