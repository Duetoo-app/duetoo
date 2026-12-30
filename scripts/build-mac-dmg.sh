#!/bin/bash
# Spec 048 — Build a branded macOS DMG installer (Duetoo.dmg) using native hdiutil.
#
# Usage:
#   scripts/build-mac-dmg.sh [--app PATH/TO/Duetoo.app] [--out PATH/TO/Duetoo.dmg] [--volume-name NAME]
#
# Env:
#   DUETOO_DMG_HEADLESS=1   Skip Finder AppleScript styling (for headless CI runners).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH=""
OUT_DMG="$REPO_ROOT/dist/Duetoo.dmg"
VOLUME_NAME="Duetoo"
NOTARIZE="${DUETOO_NOTARIZE:-0}"

usage() {
  cat <<EOF
Usage: $0 [--app PATH/TO/Duetoo.app] [--out PATH/TO/Duetoo.dmg] [--volume-name NAME] [--notarize]
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --app)
      APP_PATH="${2:-}"
      shift 2
      ;;
    --out)
      OUT_DMG="${2:-}"
      shift 2
      ;;
    --volume-name)
      VOLUME_NAME="${2:-}"
      shift 2
      ;;
    --notarize)
      NOTARIZE="1"
      shift 1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$APP_PATH" ]; then
  if [ -d "/Applications/Duetoo.app" ]; then
    APP_PATH="/Applications/Duetoo.app"
  else
    echo "ERROR: --app not provided and /Applications/Duetoo.app not found." >&2
    exit 2
  fi
fi

if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: App bundle not found at $APP_PATH" >&2
  exit 2
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/duetoo-dmg.XXXXXX")"
STAGE_DIR="$WORK_DIR/stage"
RW_DMG="$WORK_DIR/rw.dmg"
MOUNT_DIR=""

cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

echo "🎨 Generating branded DMG background..."
mkdir -p "$STAGE_DIR/.background"
python3 "$REPO_ROOT/scripts/lib/generate-dmg-background.py" \
  "$STAGE_DIR/.background/background.png"

echo "📦 Staging Duetoo.app and Applications link..."
cp -R "$APP_PATH" "$STAGE_DIR/Duetoo.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "💿 Creating writable DMG image..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOLUME_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  "$RW_DMG" >/dev/null

if [ "${DUETOO_DMG_HEADLESS:-0}" != "1" ] && command -v osascript >/dev/null 2>&1; then
  echo "✨ Applying branded Finder window layout..."
  ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
  MOUNT_DIR="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

  if [ -n "$MOUNT_DIR" ]; then
    osascript <<APPLESCRIPT || echo "⚠️ Finder styling skipped (headless or permission denied)."
tell application "Finder"
  tell disk "$VOLUME_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {240, 180, 840, 560}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set background picture of viewOptions to file ".background:background.png"
    set position of item "Duetoo.app" of container window to {170, 185}
    set position of item "Applications" of container window to {430, 185}
    close
    open
    update without registering applications
    delay 1
  end tell
end tell
APPLESCRIPT
    sync
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
    MOUNT_DIR=""
  fi
fi

mkdir -p "$(dirname "$OUT_DMG")"
rm -f "$OUT_DMG"

echo "🗜️ Compressing final DMG at $OUT_DMG..."
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$OUT_DMG" >/dev/null

if [ -n "${DUETOO_SIGN_IDENTITY:-}" ] && command -v codesign >/dev/null 2>&1; then
  echo "🔏 Signing DMG with $DUETOO_SIGN_IDENTITY..."
  codesign --force --timestamp --sign "$DUETOO_SIGN_IDENTITY" "$OUT_DMG"
fi

if [ "$NOTARIZE" = "1" ]; then
  echo "🛂 Submitting DMG to Apple Notary Service..."
  if [ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]; then
    xcrun notarytool submit "$OUT_DMG" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
  elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ]; then
    xcrun notarytool submit "$OUT_DMG" \
      --apple-id "$APPLE_ID" \
      --team-id "$APPLE_TEAM_ID" \
      --password "$APPLE_APP_PASSWORD" \
      --wait
  else
    echo "ERROR: --notarize requires NOTARY_KEYCHAIN_PROFILE or APPLE_ID+APPLE_TEAM_ID+APPLE_APP_PASSWORD" >&2
    exit 2
  fi
  echo "📎 Stapling notarization ticket..."
  xcrun stapler staple "$OUT_DMG"
  xcrun stapler validate "$OUT_DMG"
fi

echo "✅ Branded DMG ready: $OUT_DMG"
