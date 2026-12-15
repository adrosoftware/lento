#!/usr/bin/env bash
# Mac App Store build: universal, sandboxed, signed by Xcode with Apple Distribution and a
# Mac App Store profile, exported as a .pkg for App Store Connect.
#
#   make appstore            # build, archive, export → dist/appstore/Lento.pkg (no upload)
#   make appstore UPLOAD=1   # the same, then upload to App Store Connect
#
# Signing is automatic through the Apple Account signed in to Xcode (Settings › Accounts), or an
# App Store Connect API key: ASC_KEY_ID, ASC_ISSUER_ID and ~/.appstoreconnect/private_keys/AuthKey_<id>.p8.
# -allowProvisioningUpdates lets Xcode register the bundle id and create the certificate and profile
# the first time. Uploading needs the app record in App Store Connect first.
set -euo pipefail
cd "$(dirname "$0")/.."
source Config/app.env
[[ -f Config/app.local.env ]] && source Config/app.local.env
: "${TEAM_ID:?Set TEAM_ID in Config/app.local.env}"

AUTH=(-allowProvisioningUpdates)
if [[ -n "${ASC_KEY_ID:-}" ]]; then
  : "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID}"
  KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
  [[ -f "$KEY_PATH" ]] || { echo "No API key at $KEY_PATH" >&2; exit 1; }
  AUTH+=(-authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

echo "==> $APP_NAME $VERSION ($BUILD) for the Mac App Store"
scripts/bundle.sh appstore

# xcodebuild only exports archives, so wrap the bundle in one by hand.
OUT="build/appstore"
ARCHIVE="$OUT/$APP_NAME.xcarchive"
rm -rf "$ARCHIVE"
mkdir -p "$ARCHIVE/Products/Applications"
ditto "$OUT/$APP_NAME.app" "$ARCHIVE/Products/Applications/$APP_NAME.app"
cat > "$ARCHIVE/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>ArchiveVersion</key><integer>2</integer>
  <key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
  <key>Name</key><string>$APP_NAME</string>
  <key>SchemeName</key><string>$APP_NAME</string>
  <key>ApplicationProperties</key>
  <dict>
    <key>ApplicationPath</key><string>Applications/$APP_NAME.app</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>Team</key><string>$TEAM_ID</string>
    <key>Architectures</key><array><string>arm64</string><string>x86_64</string></array>
  </dict>
</dict>
</plist>
PLIST

DEST="export"; [[ "${UPLOAD:-0}" == "1" ]] && DEST="upload"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DEST</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

mkdir -p dist/appstore
echo "==> Exporting ($DEST)"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath dist/appstore "${AUTH[@]}"

if [[ "$DEST" == "upload" ]]; then
  echo "✓ Uploaded $APP_NAME $VERSION ($BUILD). It shows in App Store Connect once processed."
else
  PKG=$(ls dist/appstore/*.pkg)
  pkgutil --check-signature "$PKG" | head -3
  echo "✓ $PKG (not uploaded; run make appstore UPLOAD=1 to upload)"
fi
