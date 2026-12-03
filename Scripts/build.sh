#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/macpaint-clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
BUILD_DIR="${MACPAINT_BUILD_DIR:-.build/macpaint}"
BUILD_HELP="$(swift build --help)"
if [[ "$BUILD_HELP" == *"--debug-info-format"* ]]; then
  DEBUG_FLAGS=(--debug-info-format none)
else
  DEBUG_FLAGS=(-debug-info-format none)
fi
swift build -c release --product MacPaint --arch arm64 "${DEBUG_FLAGS[@]}" --disable-sandbox --manifest-cache local --scratch-path "$BUILD_DIR" --cache-path "$BUILD_DIR/cache" --config-path "$BUILD_DIR/config" --security-path "$BUILD_DIR/security"
BIN_DIR="$(swift build -c release --arch arm64 "${DEBUG_FLAGS[@]}" --disable-sandbox --manifest-cache local --scratch-path "$BUILD_DIR" --cache-path "$BUILD_DIR/cache" --config-path "$BUILD_DIR/config" --security-path "$BUILD_DIR/security" --show-bin-path)"
APP="$PWD/dist/MacPaint.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MacPaint" "$APP/Contents/MacOS/MacPaint"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp LICENSE "$APP/Contents/Resources/LICENSE"
rm -rf "$APP/Contents/Resources/MacPaint_MacPaintCore.bundle"
cp -R "$BIN_DIR/MacPaint_MacPaintCore.bundle" "$APP/Contents/Resources/"
swift Scripts/MakeIcon.swift "$APP/Contents/Resources"
if [[ -f Samples/Alpine.macpaint ]]; then
  cp Samples/Alpine.macpaint "$APP/Contents/Resources/Alpine.macpaint"
fi
codesign --force --deep --sign - "$APP"
# Let Finder and Launch Services notice the replaced bundle and refresh its icon.
touch "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$PWD/dist/MacPaint-Apple-Silicon.zip"
print "Built: $APP"
