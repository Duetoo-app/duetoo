#!/bin/bash
# Quick Start Script for Tablet Display
# Run this on your Mac to build and install everything

set -e

TABLET_ID="TZXW09"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "================================================"
echo "Tablet Display - Quick Start"
echo "================================================"
echo ""

# Check prerequisites
echo "Checking prerequisites..."

if ! command -v swift &> /dev/null; then
    echo "❌ Swift not found. Installing Xcode Command Line Tools..."
    xcode-select --install
    echo "⚠️  Please run this script again after installation completes."
    exit 1
fi

if ! command -v adb &> /dev/null; then
    echo "⚠️  ADB not found. Install with: brew install android-platform-tools"
    echo "   (Continuing anyway - you can install APK manually)"
    HAS_ADB=false
else
    HAS_ADB=true
fi

echo "✅ Prerequisites OK"
echo ""

# Build macOS app
echo "================================================"
echo "Building macOS app..."
echo "================================================"
cd "$PROJECT_DIR/macos"
swift build -c release

if [ -d ".build/release/TabletDisplay.app" ]; then
    echo "✅ macOS app built successfully"
    echo "   Location: $PROJECT_DIR/macos/.build/release/TabletDisplay.app"
else
    # Try using the build script
    "$PROJECT_DIR/scripts/build-macos.sh"
fi
echo ""

# Build Android app
echo "================================================"
echo "Building Android app..."
echo "================================================"
cd "$PROJECT_DIR/android"

if [ ! -f "gradlew" ]; then
    echo "Setting up Gradle wrapper..."
    gradle wrapper || {
        echo "⚠️  Gradle not found. Please install it or build manually."
        echo "   You can download the APK later from: android/app/build/outputs/apk/debug/"
    }
fi

if [ -f "gradlew" ]; then
    chmod +x gradlew
    ./gradlew assembleDebug
    
    APK_PATH="app/build/outputs/apk/debug/app-debug.apk"
    
    if [ -f "$APK_PATH" ]; then
        echo "✅ Android app built successfully"
        echo "   APK: $PROJECT_DIR/android/$APK_PATH"
        
        # Try to install if adb is available
        if [ "$HAS_ADB" = true ]; then
            echo ""
            echo "================================================"
            echo "Installing APK to tablet..."
            echo "================================================"
            
            # Check if device is connected
            if adb devices | grep -q "$TABLET_ID"; then
                echo "Found tablet: $TABLET_ID"
                adb -s "$TABLET_ID" install -r "$APK_PATH"
                echo "✅ APK installed successfully"
            else
                echo "⚠️  Tablet not connected or USB debugging not enabled"
                echo "   Available devices:"
                adb devices
                echo ""
                echo "To install manually:"
                echo "   adb -s $TABLET_ID install -r $APK_PATH"
            fi
        fi
    else
        echo "❌ APK build failed"
    fi
fi
echo ""

# Launch macOS app
echo "================================================"
echo "Launching macOS app..."
echo "================================================"
cd "$PROJECT_DIR/macos"
open .build/release/TabletDisplay.app

echo ""
echo "================================================"
echo "Setup Complete!"
echo "================================================"
echo ""
echo "Next steps:"
echo ""
echo "1. Grant permissions when prompted:"
echo "   - Screen Recording"
echo "   - Accessibility"
echo ""
echo "2. Click the display icon in menu bar"
echo "   Select 'Start Streaming'"
echo ""
echo "3. On tablet, launch Tablet Display app"
echo "   Enter the IP shown in Mac menu bar"
echo ""
echo "4. Enjoy your second screen!"
echo ""
echo "For USB connection:"
echo "   adb reverse tcp:7100 tcp:7100"
echo "   Then connect to: localhost:7100"
echo ""
