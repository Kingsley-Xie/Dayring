#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

"$ROOT/scripts/bundle.sh"

APP_DIR="$ROOT/build/Dayline.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
RELEASE_DIR="$ROOT/build/release"
STAGE_DIR="$ROOT/build/dmg_stage"
BASE_NAME="Dayline-v${VERSION}-macOS-Universal"
DMG_PATH="$RELEASE_DIR/${BASE_NAME}.dmg"
ZIP_PATH="$RELEASE_DIR/${BASE_NAME}.zip"
SUMS_PATH="$RELEASE_DIR/SHA256SUMS.txt"

rm -rf "$RELEASE_DIR" "$STAGE_DIR"
mkdir -p "$RELEASE_DIR" "$STAGE_DIR"

cp -R "$APP_DIR" "$STAGE_DIR/Dayline.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating $DMG_PATH..."
hdiutil create -volname "Dayline" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH" >/dev/null
rm -rf "$STAGE_DIR"

echo "==> Creating $ZIP_PATH..."
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "==> Generating checksums..."
(cd "$RELEASE_DIR" && shasum -a 256 "${BASE_NAME}.dmg" "${BASE_NAME}.zip" > SHA256SUMS.txt)

echo "==> Release artifacts ready:"
ls -lh "$RELEASE_DIR"
cat "$SUMS_PATH"
