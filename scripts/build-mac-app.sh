#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

# Optional: DUETOO_SKIP_INSTALL=1 skips /Applications copy.
# Optional: DUETOO_BUNDLE_DIR=/tmp/foo writes the .app there (default: SPM release dir).
# Optional: DUETOO_SKIP_SIGN=1 skips codesign.
# Optional: DUETOO_SIGN_IDENTITY overrides the Apple Development default.
SKIP_INSTALL="${DUETOO_SKIP_INSTALL:-0}"

# shellcheck source=lib/package-mac-app.sh
source "$REPO_ROOT/scripts/lib/package-mac-app.sh"

echo "🔨 Building macOS app..."
cd "$REPO_ROOT/macos"
swift build -c release

# Prefer SPM's reported bin path (robust to layout changes); fall back to
# resolving .build/release (often a symlink to out/Products/Release).
RELEASE_DIR=""
if SHOW_BIN="$(swift build -c release --show-bin-path 2>/dev/null)" \
  && [ -n "$SHOW_BIN" ] && [ -f "$SHOW_BIN/Duetoo" ]; then
  RELEASE_DIR="$(cd "$SHOW_BIN" && pwd -P)"
elif [ -e "$REPO_ROOT/macos/.build/release" ]; then
  RELEASE_DIR="$(cd "$REPO_ROOT/macos/.build/release" && pwd -P)"
else
  echo "ERROR: cannot locate SPM release products" >&2
  exit 1
fi

BUNDLE_PARENT="${DUETOO_BUNDLE_DIR:-$RELEASE_DIR}"
mkdir -p "$BUNDLE_PARENT"
APP_BUNDLE="$BUNDLE_PARENT/Duetoo.app"

package_duetoo_app "$REPO_ROOT" "$RELEASE_DIR" "$APP_BUNDLE"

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
