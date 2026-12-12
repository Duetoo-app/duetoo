#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

# Optional: DUETOO_SKIP_INSTALL=1 skips /Applications copy.
# Optional: DUETOO_BUNDLE_DIR=/tmp/foo writes the .app there (default: SPM release dir).
SKIP_INSTALL="${DUETOO_SKIP_INSTALL:-0}"

echo "🔨 Building macOS app..."
cd "$REPO_ROOT/macos"
swift build -c release

RELEASE_DIR="$(cd "$REPO_ROOT/macos/.build/release" && pwd -P)"
BUNDLE_PARENT="${DUETOO_BUNDLE_DIR:-$RELEASE_DIR}"
mkdir -p "$BUNDLE_PARENT"
APP_BUNDLE="$BUNDLE_PARENT/Duetoo.app"

echo "📦 Creating app bundle at $APP_BUNDLE ..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy binary (SPM product name is Duetoo)
cp "$RELEASE_DIR/Duetoo" "$APP_BUNDLE/Contents/MacOS/Duetoo"

# Absolute paths — relative ../../../macos breaks when .build/release is a
# symlink to out/Products/Release on modern SPM toolchains.
cp "$REPO_ROOT/macos/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$REPO_ROOT/macos/Resources/AppIcon.icns" \
  "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$REPO_ROOT/macos/Resources/MenuBarMarkTemplate.png" \
  "$APP_BUNDLE/Contents/Resources/MenuBarMarkTemplate.png"
cp "$REPO_ROOT/macos/Resources/MenuBarMarkTemplate@2x.png" \
  "$APP_BUNDLE/Contents/Resources/MenuBarMarkTemplate@2x.png"

if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns "$REPO_ROOT/macos/Resources/AppIcon.iconset" \
    -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

SIGN_IDENTITY="${DUETOO_SIGN_IDENTITY:-Apple Development: mostafa.aboheaba.dev@gmail.com (7ZVVQ2N3YG)}"
if [ "${DUETOO_SKIP_SIGN:-0}" = "1" ]; then
  echo "🔏 Code signing skipped (DUETOO_SKIP_SIGN=1)"
elif security find-identity -v -p codesigning 2>/dev/null | grep -F "$SIGN_IDENTITY" >/dev/null; then
  echo "🔏 Code signing..."
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
  echo "✅ Verifying signature..."
  codesign -vv "$APP_BUNDLE"
else
  echo "🔏 Ad-hoc sign (dev identity not found)..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

if [ "$SKIP_INSTALL" = "1" ]; then
  echo "✨ Done! Bundle at $APP_BUNDLE (install skipped)"
  exit 0
fi

echo "📲 Installing to /Applications..."
rm -rf /Applications/Duetoo.app
cp -R "$APP_BUNDLE" /Applications/

echo "✨ Done! Duetoo.app is ready in /Applications"
echo ""
echo "⚠️  If this is the first build with new bundle ID, you may need to:"
echo "    1. Remove old TabletDisplay / Duetoo entries from Privacy & Security settings"
echo "    2. Re-grant Screen Recording and Accessibility permissions"
