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

The app bundle will be at: `macos/.build/release/Duetoo.app`

**Or use the build script:**
```bash
./scripts/build-macos.sh
```

This creates a proper .app bundle with Info.plist at `macos/.build/release/Duetoo.app`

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

GitHub Actions workflow: `.github/workflows/ci.yml` (jobs `script-tests`, `android`, `macos`, `brand-assets`) on PRs/pushes to `dev` and `main`.

### Local one-liners (parity with CI)

From the repository root:

```bash
# Script unit tests (Spec 010 / AC-6)
python3 -m unittest discover -s scripts/ci/tests -v

# Android: unit tests + lint + detekt + Kover gated verify
(cd android && ./gradlew testDebugUnitTest lintDebug detekt koverXmlReportDebug koverHtmlReportDebug koverGatedVerify)

# macOS: build + tests with coverage + warning ratchet + coverage gate + SwiftLint
(cd macos && swift build && swift test --enable-code-coverage)
python3 scripts/ci/check-swift-warnings.py \
  --macos-dir macos --baseline ci/coverage-baseline.json --scratch-path macos/.build-warnings --warnings-as-errors
COV_JSON=$(cd macos && swift test --show-codecov-path)
PROF="$(dirname "$COV_JSON")/default.profdata"
BIN_DIR=$(cd macos && swift build --show-bin-path)
BIN=""
for candidate in DuetooPackageTests DuetooCoreTests; do
  CAND="${BIN_DIR}/${candidate}.xctest/Contents/MacOS/${candidate}"
  [ -x "$CAND" ] && BIN="$CAND" && break
done
mkdir -p macos/.build/ci
xcrun llvm-cov export "$BIN" -instr-profile="$PROF" \
  -ignore-filename-regex='Tests/|\.build/' -format=lcov \
  > macos/.build/ci/duetoo.lcov
python3 scripts/ci/check-swift-coverage.py \
  --report macos/.build/ci/duetoo.lcov \
  --gates ci/coverage-gates.json \
  --baseline ci/coverage-baseline.json
(cd macos && swiftlint lint --config .swiftlint.yml --baseline .swiftlint.baseline.json --strict Sources)

# Brand assets (needs Pillow, numpy, and rsvg-convert / librsvg)
python3 -m pip install --user 'Pillow==10.4.0' 'numpy==1.26.4'
python3 brand/verify_assets.py
```

Gate config: `ci/coverage-gates.json` (single source of truth for gated paths/classes). Measured baselines: `ci/coverage-baseline.json`.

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
