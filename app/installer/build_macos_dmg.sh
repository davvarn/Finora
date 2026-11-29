#!/usr/bin/env bash
# Packages Finora.app into an installable macOS .dmg disk image with an /Applications drag-and-drop shortcut.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_DIR="$(cd "$APP_DIR/.." && pwd)"
DIST_DIR="$REPO_DIR/dist"

mkdir -p "$DIST_DIR"
cd "$APP_DIR"

echo "==> Building Finora for macOS (Release)..."
flutter pub get
flutter build macos --release

APP_BUNDLE="$APP_DIR/build/macos/Build/Products/Release/Finora.app"
if [ ! -d "$APP_BUNDLE" ]; then
  echo "Error: $APP_BUNDLE not found!"
  exit 1
fi

# Ad-hoc codesign preserving Release.entitlements (network.client) so macOS allows outgoing connections
codesign --force --deep --entitlements "$APP_DIR/macos/Runner/Release.entitlements" --sign - "$APP_BUNDLE" || true

STAGING_DIR="$(mktemp -d)"
cp -R "$APP_BUNDLE" "$STAGING_DIR/Finora.app"
ln -s /Applications "$STAGING_DIR/Applications"

DMG_PATH="$DIST_DIR/Finora-macOS.dmg"
rm -f "$DMG_PATH"

echo "==> Creating macOS DMG installer: $DMG_PATH"
hdiutil create \
  -volname "Finora" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"
echo "==> Successfully created: $DMG_PATH"
