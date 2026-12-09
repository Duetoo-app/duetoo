# Build Instructions

## Prerequisites

### macOS App
- **Platform:** macOS 14.0 or later
- **Tools:** 
  - Swift 5.9+ (comes with Xcode)
  - Xcode Command Line Tools: `xcode-select --install`
  
### Android App
- **Platform:** Any (macOS, Linux, Windows)
- **Tools:**
  - Java 17 (or 11+)
  - Gradle 8.2+ (or use the included wrapper)
  - Android SDK (optional, for adb)

## Building

### macOS App

```bash
cd macos
swift build -c release
```

The app bundle will be at: `macos/.build/release/TabletDisplay.app`

**Or use the build script:**
```bash
./scripts/build-macos.sh
```

This creates a proper .app bundle with Info.plist at `macos/.build/release/TabletDisplay.app`

### Android App

```bash
cd android

# Generate Gradle wrapper if needed
gradle wrapper

# Build debug APK
./gradlew assembleDebug
```

The APK will be at: `android/app/build/outputs/apk/debug/app-debug.apk`

**Or use the build script:**
```bash
./scripts/build-android.sh
```

## Verification Checklist

- [ ] macOS app compiles without errors
- [ ] Android app compiles without errors
- [ ] APK can be installed on device
- [ ] macOS app requests permissions correctly
- [ ] Network connection works
- [ ] Video streaming works
- [ ] Touch input works

## Known Build Issues

### macOS: "swift: command not found"
- Install Xcode or Xcode Command Line Tools
- Verify: `swift --version`

### Android: "gradlew: command not found"
- Run `gradle wrapper` first
- Or download Gradle manually

### Android: Missing icons
- Icons are provided as adaptive-icon XML
- If build fails, see `android/ICONS.md`

### macOS: Private API warnings
- CGVirtualDisplay is a private API
- May generate warnings but should still compile
- May not work on all macOS versions

## Development Build vs Release Build

### macOS
- Debug: `swift build`
- Release: `swift build -c release`
- With optimizations: `swift build -c release -Xswiftc -O`

### Android
- Debug: `./gradlew assembleDebug`
- Release: `./gradlew assembleRelease` (requires signing)

## Continuous Integration

For CI/CD, use these commands:

```yaml
# macOS
- name: Build macOS app
  run: |
    cd macos
    swift build -c release
    
# Android
- name: Build Android app
  run: |
    cd android
    ./gradlew assembleDebug --no-daemon
```

## Troubleshooting

### Swift compilation is slow
- Use `swift build -j 1` to reduce parallelism
- Use `swift build --verbose` to see progress

### Gradle is slow
- Add `org.gradle.daemon=true` to `gradle.properties`
- Use `--parallel` flag
- Use `--build-cache` flag

### Out of memory
- For Gradle: Increase heap in `gradle.properties`
- For Swift: Set `SWIFTC_MAXIMUM_DETERMINISM_CACHE_SIZE`
