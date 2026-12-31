#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIGURATION="${1:-debug}"

if [[ $# -gt 1 || ( "$CONFIGURATION" != "debug" && "$CONFIGURATION" != "release" ) ]]; then
    echo "Usage: $0 [debug|release]" >&2
    exit 2
fi

BUILD_DIR="$PROJECT_ROOT/.build"
DIST_DIR="$PROJECT_ROOT/dist"
APP_BUNDLE="$DIST_DIR/NotchNotes.app"
mkdir -p "$BUILD_DIR/module-cache" "$BUILD_DIR/cache" "$DIST_DIR"

export CLANG_MODULE_CACHE_PATH="$BUILD_DIR/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$BUILD_DIR/module-cache"
SWIFT_FLAGS=(--scratch-path "$BUILD_DIR" --cache-path "$BUILD_DIR/cache")
if [[ "${NOTCHNOTES_DISABLE_SWIFT_SANDBOX:-0}" == "1" ]]; then
    SWIFT_FLAGS+=(--disable-sandbox)
fi

cd "$PROJECT_ROOT"
swift build \
    "${SWIFT_FLAGS[@]}" \
    --configuration "$CONFIGURATION" \
    --product NotchNotes

BIN_DIR="$(swift build \
    "${SWIFT_FLAGS[@]}" \
    --configuration "$CONFIGURATION" \
    --show-bin-path)"

STAGING_DIR="$(mktemp -d "$DIST_DIR/.NotchNotes.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
STAGED_APP="$STAGING_DIR/NotchNotes.app"
mkdir -p "$STAGED_APP/Contents/MacOS"
cp "$BIN_DIR/NotchNotes" "$STAGED_APP/Contents/MacOS/NotchNotes"
cp "$PROJECT_ROOT/Resources/Info.plist" "$STAGED_APP/Contents/Info.plist"
plutil -lint "$STAGED_APP/Contents/Info.plist"

if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - --timestamp=none "$STAGED_APP"
fi

rm -rf "$APP_BUNDLE"
mv "$STAGED_APP" "$APP_BUNDLE"
echo "Built $APP_BUNDLE"
