#!/usr/bin/env bash
# Build the app with SwiftPM and assemble a signed .app bundle.
#   scripts/bundle.sh debug     → build/debug/<App>.app   (native arch, ad-hoc signed, -Onone)
#   scripts/bundle.sh dev       → build/debug/<App>.app   (native arch, optimized: what make dev runs)
#   scripts/bundle.sh release   → build/release/<App>.app (universal, Developer ID + hardened runtime)
#   scripts/bundle.sh appstore  → build/appstore/<App>.app (universal, ad hoc; scripts/appstore.sh signs it)
# Every build is sandboxed (Resources/Lento.entitlements).
set -euo pipefail
cd "$(dirname "$0")/.."
source Config/app.env
[[ -f Config/app.local.env ]] && source Config/app.local.env
CONFIG="${1:-debug}"
OUT="${OUT:-build/$CONFIG}"
APP="$OUT/$APP_NAME.app"

if [[ "$CONFIG" == "appstore" ]]; then
  # No Sparkle in the Mac App Store build (Package.swift reads LENTO_APPSTORE). Building without it
  # would drop Sparkle from Package.resolved, so keep the file as it was.
  cp Package.resolved build/Package.resolved.keep 2>/dev/null || { mkdir -p build && cp Package.resolved build/Package.resolved.keep; }
  LENTO_APPSTORE=1 swift build -c release --arch arm64 --arch x86_64 --scratch-path .build-appstore
  mv build/Package.resolved.keep Package.resolved
  BIN_DIR=".build-appstore/apple/Products/Release"
elif [[ "$CONFIG" == "release" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_DIR=".build/apple/Products/Release"
elif [[ "$CONFIG" == "dev" ]]; then
  # Optimized like a release, so the speed you see is the real speed; LENTO_DEV keeps dev-only hooks.
  swift build -c release -Xswiftc -DLENTO_DEV
  BIN_DIR="$(swift build -c release -Xswiftc -DLENTO_DEV --show-bin-path)"
  OUT="${OUT_OVERRIDE:-build/debug}"; APP="$OUT/$APP_NAME.app"
else
  swift build -c debug
  BIN_DIR="$(swift build -c debug --show-bin-path)"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Lento" "$APP/Contents/MacOS/$APP_NAME"
# Bundled fonts (Lora, SIL OFL), registered through ATSApplicationFontsPath.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
cp LICENSE THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/"
cp Resources/PrivacyInfo.xcprivacy Resources/container-migration.plist Resources/starter-feeds.json "$APP/Contents/Resources/"
cp -R Resources/themes "$APP/Contents/Resources/"
cp -R Resources/readability "$APP/Contents/Resources/"
# Sparkle (every build but the Mac App Store one), loaded through @executable_path/../Frameworks.
if [[ "$CONFIG" != "appstore" && -d "$BIN_DIR/Sparkle.framework" ]]; then
  mkdir -p "$APP/Contents/Frameworks"
  ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
fi
# SwiftPM resource bundles of dependencies, if any.
# SwiftPM resource bundles (GRDB's privacy manifest, ...), not the tests' fixtures. They hold no
# code, so drop the CFBundleExecutable SwiftPM writes: App Store Connect rejects a bundle whose
# executable is missing.
for b in "$BIN_DIR"/*.bundle; do
  [[ -e "$b" ]] || continue
  [[ "$(basename "$b")" == *Tests.bundle ]] && continue
  cp -R "$b" "$APP/Contents/Resources/"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleExecutable" "$APP/Contents/Resources/$(basename "$b")/Contents/Info.plist" 2>/dev/null || true
done

sed -e "s/__APP_NAME__/$APP_NAME/g" -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" \
    -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" -e "s/__MIN_MACOS__/$MIN_MACOS/g" \
    Resources/Info.plist.in > "$APP/Contents/Info.plist"

# Only the Developer ID build updates itself: feed, public key, and Sparkle's installer service,
# which a sandboxed app needs to replace itself.
ENT_RELEASE="build/release.entitlements"
if [[ "$CONFIG" == "release" ]]; then
  PL="$APP/Contents/Info.plist"; PB=/usr/libexec/PlistBuddy
  $PB -c "Add :SUFeedURL string $SPARKLE_FEED_URL" "$PL"
  $PB -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$PL"
  $PB -c "Add :SUEnableInstallerLauncherService bool true" "$PL"
  $PB -c "Add :SUEnableAutomaticChecks bool true" "$PL"
  $PB -c "Add :SUScheduledCheckInterval integer 86400" "$PL"
  mkdir -p build
  cp Resources/Lento.entitlements "$ENT_RELEASE"
  $PB -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name array" "$ENT_RELEASE"
  $PB -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name:0 string $BUNDLE_ID-spks" "$ENT_RELEASE"
  $PB -c "Add :com.apple.security.temporary-exception.mach-lookup.global-name:1 string $BUNDLE_ID-spki" "$ENT_RELEASE"
fi

ICONSET="build/AppIcon.iconset"
if [[ ! -f build/AppIcon.icns ]]; then
  swift scripts/make-icon.swift "$ICONSET" && iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ "$CONFIG" == "appstore" ]]; then
  # Signed ad hoc with the sandbox entitlements; scripts/appstore.sh's export re-signs it with
  # Apple Distribution and the Mac App Store profile, keeping these entitlements.
  codesign --force --options runtime --sign - --entitlements Resources/Lento.entitlements "$APP"
elif [[ "$CONFIG" == "release" ]]; then
  : "${SIGN_IDENTITY:?Set SIGN_IDENTITY in Config/app.local.env (see Config/app.local.env.example)}"
  # Inside out: Sparkle's helpers, then the framework, then the app (Sparkle's sandboxing guide).
  FW="$APP/Contents/Frameworks/Sparkle.framework"
  if [[ -d "$FW" ]]; then
    SIGN=(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY")
    "${SIGN[@]}" "$FW/Versions/B/XPCServices/Installer.xpc"
    "${SIGN[@]}" --preserve-metadata=entitlements "$FW/Versions/B/XPCServices/Downloader.xpc"
    "${SIGN[@]}" "$FW/Versions/B/Autoupdate"
    "${SIGN[@]}" "$FW/Versions/B/Updater.app"
    "${SIGN[@]}" "$FW"
  fi
  codesign --force --options runtime --timestamp \
    --entitlements "$ENT_RELEASE" \
    --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
elif [[ "${SANDBOX:-1}" == "0" ]]; then
  # Debug only, for the screenshot tooling: an unsandboxed copy that can read and write outside its container.
  ENT="build/debug-nosandbox.entitlements"
  cp Resources/Lento.entitlements "$ENT"
  /usr/libexec/PlistBuddy -c "Set :com.apple.security.app-sandbox false" "$ENT"
  codesign --force --sign - --entitlements "$ENT" "$APP"
else
  codesign --force --sign - --entitlements Resources/Lento.entitlements "$APP"
fi
echo "Built $APP"
