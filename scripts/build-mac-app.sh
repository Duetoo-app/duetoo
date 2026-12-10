#!/bin/bash
set -e

cd "$(dirname "$0")/.."

echo "🔨 Building macOS app..."
cd macos
swift build -c release

echo "📦 Creating app bundle..."
cd .build/release

# Clean old bundle
rm -rf Duetoo.app

# Create bundle structure
mkdir -p Duetoo.app/Contents/MacOS
mkdir -p Duetoo.app/Contents/Resources

# Copy binary (SPM product name is Duetoo)
cp Duetoo Duetoo.app/Contents/MacOS/Duetoo

# Single source of truth: repo macos/Info.plist
cp ../../../macos/Info.plist Duetoo.app/Contents/Info.plist

# Brand resources: app icon + menu bar template (1x/2x)
cp ../../../macos/Resources/AppIcon.icns Duetoo.app/Contents/Resources/AppIcon.icns
cp ../../../macos/Resources/MenuBarMarkTemplate.png \
  Duetoo.app/Contents/Resources/MenuBarMarkTemplate.png
cp ../../../macos/Resources/MenuBarMarkTemplate@2x.png \
  "Duetoo.app/Contents/Resources/MenuBarMarkTemplate@2x.png"

# Prefer iconutil-built icns on macOS when available
if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns ../../../macos/Resources/AppIcon.iconset \
    -o Duetoo.app/Contents/Resources/AppIcon.icns
fi

echo "🔏 Code signing..."
# Use Apple Development certificate
codesign --force --deep --sign "Apple Development: mostafa.aboheaba.dev@gmail.com (7ZVVQ2N3YG)" Duetoo.app

echo "✅ Verifying signature..."
codesign -vv Duetoo.app

echo "📲 Installing to /Applications..."
rm -rf /Applications/Duetoo.app
cp -R Duetoo.app /Applications/

echo "✨ Done! Duetoo.app is ready in /Applications"
echo ""
echo "⚠️  If this is the first build with new bundle ID, you may need to:"
echo "    1. Remove old TabletDisplay / Duetoo entries from Privacy & Security settings"
echo "    2. Re-grant Screen Recording and Accessibility permissions"
