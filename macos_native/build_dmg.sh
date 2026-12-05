#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="$ROOT_DIR/macos_native/Sources"
OUT_DIR="$ROOT_DIR/build/macos_native"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$OUT_DIR/epic_pen_clone.app"
VERSION_FILE="$ROOT_DIR/VERSION_SEQ"
ENTITLEMENTS="$ROOT_DIR/macos_native/Release.entitlements"
ICONSET_SRC="$ROOT_DIR/macos/Runner/Assets.xcassets/AppIcon.appiconset"

# Increment sequential build version
if [ -f "$VERSION_FILE" ]; then
  PREV_VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
else
  PREV_VERSION="0"
fi
if ! [[ "$PREV_VERSION" =~ ^[0-9]+$ ]]; then
  PREV_VERSION="0"
fi
SEQ_VERSION=$((PREV_VERSION + 1))
printf "%s\n" "$SEQ_VERSION" > "$VERSION_FILE"

BUILD_YEAR="$(date +%Y)"
BUILD_MONTH="$(date +%m)"
BUILD_DAY="$(date +%d)"
BUILD_HOUR="$(date +%H%M)"
DMG_NAME="penScreen-${SEQ_VERSION}-${BUILD_YEAR}-${BUILD_MONTH}-${BUILD_DAY}-${BUILD_HOUR}.dmg"
mkdir -p "$DIST_DIR"
DMG_OUT="$DIST_DIR/$DMG_NAME"
echo "Build version: $SEQ_VERSION -> dist/$DMG_NAME"

if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
echo "Using DEVELOPER_DIR=${DEVELOPER_DIR:-default}"
echo "Using macOS SDK: $SDK_PATH"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR" "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

SOURCES=(
  "$SRC_DIR/LicenseManager.swift"
  "$SRC_DIR/GlobalHotKeyManager.swift"
  "$SRC_DIR/Models.swift"
  "$SRC_DIR/PresenterHUDManager.swift"
  "$SRC_DIR/CanvasOverlayWindow.swift"
  "$SRC_DIR/ToolbarWindow.swift"
  "$SRC_DIR/SettingsWindow.swift"
  "$SRC_DIR/AppDelegate.swift"
  "$SRC_DIR/main.swift"
)

echo "=== Compiling x86_64 slice (AppKit/CoreGraphics + Carbon hotkeys, no Metal) ==="
xcrun swiftc \
  -O \
  -sdk "$SDK_PATH" \
  -target x86_64-apple-macos12.0 \
  -framework Cocoa \
  -framework Carbon \
  -Xlinker -dead_strip_dylibs \
  "${SOURCES[@]}" \
  -o "$OUT_DIR/epic_pen_clone_x86_64"

echo "=== Compiling arm64 slice (AppKit/CoreGraphics + Carbon hotkeys, no Metal) ==="
xcrun swiftc \
  -O \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macos12.0 \
  -framework Cocoa \
  -framework Carbon \
  -Xlinker -dead_strip_dylibs \
  "${SOURCES[@]}" \
  -o "$OUT_DIR/epic_pen_clone_arm64"

echo "=== Creating universal binary ==="
lipo -create \
  "$OUT_DIR/epic_pen_clone_x86_64" \
  "$OUT_DIR/epic_pen_clone_arm64" \
  -output "$APP_BUNDLE/Contents/MacOS/epic_pen_clone"

rm -f "$OUT_DIR/epic_pen_clone_x86_64" "$OUT_DIR/epic_pen_clone_arm64"
chmod +x "$APP_BUNDLE/Contents/MacOS/epic_pen_clone"

echo "=== Verifying linked libraries (ensuring zero Metal dependency) ==="
lipo -info "$APP_BUNDLE/Contents/MacOS/epic_pen_clone"
otool -L "$APP_BUNDLE/Contents/MacOS/epic_pen_clone"
if otool -L "$APP_BUNDLE/Contents/MacOS/epic_pen_clone" | grep -qiE "Metal\.framework|MetalKit\.framework"; then
  echo "ERROR: Metal.framework was unexpectedly linked!"
  exit 1
fi
if nm -u "$APP_BUNDLE/Contents/MacOS/epic_pen_clone" 2>/dev/null | grep -qiE "MTLCreate|MTLCopyAllDevices"; then
  echo "ERROR: Direct Metal API symbol reference detected!"
  exit 1
fi

echo "=== Building AppIcon.icns ==="
ICONSET_TMP="$(mktemp -d /tmp/epic_pen_iconset.XXXXXX)/AppIcon.iconset"
mkdir -p "$ICONSET_TMP"
cp "$ICONSET_SRC/app_icon_16.png"   "$ICONSET_TMP/icon_16x16.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET_TMP/icon_16x16@2x.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET_TMP/icon_32x32.png"
cp "$ICONSET_SRC/app_icon_64.png"   "$ICONSET_TMP/icon_32x32@2x.png"
cp "$ICONSET_SRC/app_icon_128.png"  "$ICONSET_TMP/icon_128x128.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET_TMP/icon_128x128@2x.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET_TMP/icon_256x256.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET_TMP/icon_256x256@2x.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET_TMP/icon_512x512.png"
cp "$ICONSET_SRC/app_icon_1024.png" "$ICONSET_TMP/icon_512x512@2x.png"
iconutil -c icns "$ICONSET_TMP" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_TMP")"

cp "$ROOT_DIR/macos_native/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $SEQ_VERSION" "$APP_BUNDLE/Contents/Info.plist"
printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

echo "=== Signing .app bundle ==="
xattr -cr "$APP_BUNDLE"
codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE" 2>&1

echo "=== Creating compressed DMG ==="
STAGE="$(mktemp -d /tmp/epic_pen_native_dmg.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP_BUNDLE" "$STAGE/epic_pen_clone.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG_OUT"
hdiutil create \
  -volname "Epic Pen Clone" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_OUT"

xattr -c "$DMG_OUT"
hdiutil verify "$DMG_OUT"
ls -lh "$APP_BUNDLE/Contents/MacOS/epic_pen_clone" "$DMG_OUT"
shasum -a 256 "$DMG_OUT"
