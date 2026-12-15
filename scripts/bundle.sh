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

if [[ "$CONFIG" == "release" || "$CONFIG" == "appstore" ]]; then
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
# SwiftPM resource bundles of dependencies, if any.
for b in "$BIN_DIR"/*.bundle; do [[ -e "$b" ]] && cp -R "$b" "$APP/Contents/Resources/"; done

sed -e "s/__APP_NAME__/$APP_NAME/g" -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" \
    -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" -e "s/__MIN_MACOS__/$MIN_MACOS/g" \
    Resources/Info.plist.in > "$APP/Contents/Info.plist"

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
  codesign --force --options runtime --timestamp \
    --entitlements Resources/Lento.entitlements \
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
