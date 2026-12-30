#!/bin/bash
# Spec 008 — package SPM release products into Duetoo.app.
# Intended to be sourced: `source scripts/lib/package-mac-app.sh`
#
# package_duetoo_app REPO_ROOT RELEASE_DIR APP_BUNDLE
#   REPO_ROOT   — repository root (contains macos/Info.plist, macos/Resources)
#   RELEASE_DIR — resolved SPM products dir (binary + Duetoo_Duetoo.bundle)
#   APP_BUNDLE  — destination path ending in Duetoo.app
#
# Env:
#   DUETOO_SKIP_SIGN=1           — skip codesign
#   DUETOO_SIGN_IDENTITY=...     — override default Apple Development identity

package_duetoo_app() {
  local repo_root="$1"
  local release_dir="$2"
  local app_bundle="$3"

  if [ -z "$repo_root" ] || [ -z "$release_dir" ] || [ -z "$app_bundle" ]; then
    echo "package_duetoo_app: need REPO_ROOT RELEASE_DIR APP_BUNDLE" >&2
    return 2
  fi
  if [ ! -x "$release_dir/Duetoo" ] && [ ! -f "$release_dir/Duetoo" ]; then
    echo "package_duetoo_app: missing binary at $release_dir/Duetoo" >&2
    return 2
  fi

  echo "📦 Creating app bundle at $app_bundle ..."
  rm -rf "$app_bundle"
  mkdir -p "$app_bundle/Contents/MacOS"
  mkdir -p "$app_bundle/Contents/Resources"

  cp "$release_dir/Duetoo" "$app_bundle/Contents/MacOS/Duetoo"

  # Absolute paths from repo root — relative ../../../macos breaks when
  # .build/release is a symlink to out/Products/Release.
  cp "$repo_root/macos/Info.plist" "$app_bundle/Contents/Info.plist"
  cp "$repo_root/macos/Resources/AppIcon.icns" \
    "$app_bundle/Contents/Resources/AppIcon.icns"
  cp "$repo_root/macos/Resources/MenuBarMarkTemplate.png" \
    "$app_bundle/Contents/Resources/MenuBarMarkTemplate.png"
  cp "$repo_root/macos/Resources/MenuBarMarkTemplate@2x.png" \
    "$app_bundle/Contents/Resources/MenuBarMarkTemplate@2x.png"
  cp "$repo_root/macos/Resources/BrandLockup.png" \
    "$app_bundle/Contents/Resources/BrandLockup.png"
  cp "$repo_root/macos/Resources/BrandLockup@2x.png" \
    "$app_bundle/Contents/Resources/BrandLockup@2x.png"
  cp "$repo_root/macos/Resources/BrandMark.png" \
    "$app_bundle/Contents/Resources/BrandMark.png"
  cp "$repo_root/macos/Resources/BrandMark@2x.png" \
    "$app_bundle/Contents/Resources/BrandMark@2x.png"

  # SPM resource bundles required by Bundle.module (Duetoo_Duetoo + Duetoo_DuetooCore .lproj).
  if [ -d "$release_dir/Duetoo_Duetoo.bundle" ]; then
    rm -rf "$app_bundle/Contents/Resources/Duetoo_Duetoo.bundle"
    cp -R "$release_dir/Duetoo_Duetoo.bundle" \
      "$app_bundle/Contents/Resources/Duetoo_Duetoo.bundle"
  else
    echo "package_duetoo_app: missing $release_dir/Duetoo_Duetoo.bundle" >&2
    return 2
  fi
  if [ -d "$release_dir/Duetoo_DuetooCore.bundle" ]; then
    rm -rf "$app_bundle/Contents/Resources/Duetoo_DuetooCore.bundle"
    cp -R "$release_dir/Duetoo_DuetooCore.bundle" \
      "$app_bundle/Contents/Resources/Duetoo_DuetooCore.bundle"
  fi

  if command -v iconutil >/dev/null 2>&1 \
    && [ -d "$repo_root/macos/Resources/AppIcon.iconset" ]; then
    iconutil -c icns "$repo_root/macos/Resources/AppIcon.iconset" \
      -o "$app_bundle/Contents/Resources/AppIcon.icns"
  fi

  local sign_identity="${DUETOO_SIGN_IDENTITY:-Apple Development: mostafa.aboheaba.dev@gmail.com (7ZVVQ2N3YG)}"
  local entitlements="$repo_root/macos/Duetoo.entitlements"
  if [ "${DUETOO_SKIP_SIGN:-0}" = "1" ]; then
    echo "🔏 Code signing skipped (DUETOO_SKIP_SIGN=1)"
  elif ! command -v codesign >/dev/null 2>&1; then
    echo "🔏 codesign not available; leaving unsigned"
  elif security find-identity -v -p codesigning 2>/dev/null \
    | grep -F "$sign_identity" >/dev/null; then
    echo "🔏 Code signing with $sign_identity..."
    if [[ "$sign_identity" == *"Developer ID Application"* ]] || [ "${DUETOO_HARDENED_RUNTIME:-0}" = "1" ]; then
      if [ -f "$entitlements" ]; then
        codesign --force --deep --options runtime --timestamp \
          --entitlements "$entitlements" --sign "$sign_identity" "$app_bundle"
      else
        codesign --force --deep --options runtime --timestamp \
          --sign "$sign_identity" "$app_bundle"
      fi
    else
      codesign --force --deep --sign "$sign_identity" "$app_bundle"
    fi
    echo "✅ Verifying signature..."
    codesign -vv "$app_bundle"
  else
    echo "🔏 Ad-hoc sign (dev identity not found)..."
    codesign --force --deep --sign - "$app_bundle"
  fi
}
