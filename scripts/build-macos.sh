#!/bin/bash
set -e

echo "Building Duetoo macOS App..."

cd "$(dirname "$0")/../macos"

# Build with Swift Package Manager
swift build -c release

# Create app bundle
APP_NAME="Duetoo"
BUILD_DIR=".build/release"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES"

# Copy executable
cp "$BUILD_DIR/$APP_NAME" "$MACOS_DIR/"

# Copy Info.plist (source of truth) + brand icons
cp Info.plist "$CONTENTS/"
cp Resources/AppIcon.icns "$RESOURCES/"
cp Resources/MenuBarMarkTemplate.png "$RESOURCES/"
cp "Resources/MenuBarMarkTemplate@2x.png" "$RESOURCES/"

# Create PkgInfo
echo "APPL????" > "$CONTENTS/PkgInfo"

echo "✅ Build complete: $APP_BUNDLE"
echo ""
echo "To run:"
echo "  open $APP_BUNDLE"
echo ""
echo "⚠️  Important: Grant permissions in System Settings > Privacy & Security:"
echo "  1. Screen Recording"
echo "  2. Accessibility"
