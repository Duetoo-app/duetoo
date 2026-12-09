#!/bin/bash
set -e

echo "Building Tablet Display macOS App..."

cd "$(dirname "$0")/../macos"

# Build with Swift Package Manager
swift build -c release

# Create app bundle
APP_NAME="TabletDisplay"
BUILD_DIR=".build/release"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS"
mkdir -p "$RESOURCES"

# Copy executable
cp "$BUILD_DIR/$APP_NAME" "$MACOS/"

# Copy Info.plist
cp Info.plist "$CONTENTS/"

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
