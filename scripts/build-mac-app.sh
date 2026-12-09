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

# Copy binary
cp TabletDisplay Duetoo.app/Contents/MacOS/Duetoo

# Create Info.plist with fixed bundle identifier
cat > Duetoo.app/Contents/Info.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Duetoo</string>
    <key>CFBundleIdentifier</key>
    <string>com.dutoo.dutoo</string>
    <key>CFBundleName</key>
    <string>Duetoo</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Duetoo needs local network access to communicate with your tablet.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_duetoo._tcp</string>
    </array>
</dict>
</plist>
EOF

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
echo "    1. Remove old TabletDisplay entries from Privacy & Security settings"
echo "    2. Re-grant Screen Recording and Accessibility permissions"
