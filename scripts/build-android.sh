#!/bin/bash
set -e

echo "Building Tablet Display Android App..."

cd "$(dirname "$0")/../android"

# Check if Gradle wrapper exists
if [ ! -f "gradlew" ]; then
    echo "Setting up Gradle wrapper..."
    gradle wrapper
fi

# Make gradlew executable
chmod +x gradlew

# Build debug APK
echo "Building debug APK..."
./gradlew assembleDebug

# Output location
APK_PATH="app/build/outputs/apk/debug/app-debug.apk"

if [ -f "$APK_PATH" ]; then
    echo ""
    echo "✅ Build complete!"
    echo ""
    echo "APK location: $APK_PATH"
    echo ""
    echo "To install on device:"
    echo "  adb install -r $APK_PATH"
    echo ""
    echo "Or copy to device and install manually:"
    echo "  1. Enable 'Install from unknown sources' in device settings"
    echo "  2. Copy APK to device"
    echo "  3. Open APK file and install"
else
    echo "❌ Build failed - APK not found"
    exit 1
fi
