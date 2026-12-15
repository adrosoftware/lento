#!/usr/bin/env bash
# One command: bump build → universal Release build → Developer ID sign (hardened runtime)
# → DMG → notarize (notarytool, waits) → staple → verify → Sparkle signature and appcast.
#
#   make release                 # bumps BUILD, keeps VERSION
#   make release VERSION=0.2.0   # sets VERSION too
#
# Public identity: Config/app.env. Personal signing/notary settings: Config/app.local.env (untracked).
# Credentials themselves stay in the macOS keychain; nothing secret is in git.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV=Config/app.env
LOCAL=Config/app.local.env
source "$ENV"
if [[ ! -f "$LOCAL" ]]; then
  echo "Missing $LOCAL. Copy Config/app.local.env.example to $LOCAL and fill in your Team ID and signing identity." >&2
  exit 1
fi
source "$LOCAL"

# --- version ------------------------------------------------------------------
NEW_VERSION="${RELEASE_VERSION:-$VERSION}"
NEW_BUILD=$((BUILD + 1))
sed -i '' -e "s/^VERSION=.*/VERSION=$NEW_VERSION/" -e "s/^BUILD=.*/BUILD=$NEW_BUILD/" "$ENV"
source "$ENV"; source "$LOCAL"
echo "==> $APP_NAME $VERSION ($BUILD)"

# --- preflight: signing identity ------------------------------------------------
if ! security find-identity -v -p codesigning | grep -q "$SIGN_IDENTITY"; then
  echo "Signing identity not found: $SIGN_IDENTITY" >&2
  echo "Install your Developer ID Application certificate (Xcode › Settings › Accounts › Manage Certificates)." >&2
  exit 1
fi

# --- preflight: notarization credentials -----------------------------------------
NOTARY_ARGS=()
if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
  echo "==> Notarizing with keychain profile '$NOTARY_PROFILE'"
else
  # Fall back to the Apple ID items the Poiesis release already keeps in the keychain.
  # Read into this process only; never echoed or exported to the shell.
  read_item() { [[ -n "${1:-}" ]] || return 0; security find-generic-password -s "$1" -w 2>/dev/null || true; }
  APPLE_ID="$(read_item "$NOTARY_KEYCHAIN_APPLE_ID")"
  APPLE_PW="$(read_item "$NOTARY_KEYCHAIN_PASSWORD")"
  APPLE_TEAM="$(read_item "$NOTARY_KEYCHAIN_TEAM_ID")"
  APPLE_TEAM="${APPLE_TEAM:-$TEAM_ID}"
  if [[ -z "$APPLE_ID" || -z "$APPLE_PW" ]]; then
    echo "No notarization credentials." >&2
    echo "Run once:  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <your Apple ID> --team-id $TEAM_ID" >&2
    exit 1
  fi
  NOTARY_ARGS=(--apple-id "$APPLE_ID" --password "$APPLE_PW" --team-id "$APPLE_TEAM")
  echo "==> Notarizing with Apple ID from keychain items ($NOTARY_KEYCHAIN_APPLE_ID)"
fi

# --- build & sign -----------------------------------------------------------------
scripts/bundle.sh release
APP="build/release/$APP_NAME.app"

# --- package ------------------------------------------------------------------------
DIST="dist"
mkdir -p "$DIST"
DMG="$DIST/$APP_NAME-$VERSION.dmg"
# Build in a writable image mounted at a private folder rather than with -srcfolder, which
# mounts under /Volumes: macOS can refuse that without the Removable Volumes permission.
WORK="$(mktemp -d)"
SIZE_MB=$(( $(du -sm "$APP" | cut -f1) + 40 ))
hdiutil create -size "${SIZE_MB}m" -fs HFS+ -volname "$APP_NAME" -layout NONE "$WORK/rw.dmg" >/dev/null
hdiutil attach -nobrowse -noautoopen -mountpoint "$WORK/mnt" "$WORK/rw.dmg" >/dev/null
ditto "$APP" "$WORK/mnt/$APP_NAME.app"
ln -s /Applications "$WORK/mnt/Applications"
hdiutil detach "$WORK/mnt" >/dev/null
rm -f "$DMG"
hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
rm -rf "$WORK"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"

# --- notarize -----------------------------------------------------------------------
echo "==> Submitting to Apple notary service (this waits)…"
LOG="$DIST/notary-$VERSION-$BUILD.json"
set +e
xcrun notarytool submit "$DMG" "${NOTARY_ARGS[@]}" --wait --output-format json > "$LOG"
STATUS=$?
set -e
SUB_ID="$(/usr/bin/plutil -extract id raw -o - "$LOG" 2>/dev/null || true)"
RESULT="$(/usr/bin/plutil -extract status raw -o - "$LOG" 2>/dev/null || true)"
echo "    submission id: ${SUB_ID:-?}  status: ${RESULT:-?}"
if [[ $STATUS -ne 0 || "$RESULT" != "Accepted" ]]; then
  echo "Notarization failed. Details:" >&2
  [[ -n "$SUB_ID" ]] && xcrun notarytool log "$SUB_ID" "${NOTARY_ARGS[@]}" >&2 || cat "$LOG" >&2
  exit 1
fi

# --- staple & verify ------------------------------------------------------------------
xcrun stapler staple "$DMG"
xcrun stapler staple "$APP"
xcrun stapler validate "$DMG"
xcrun stapler validate "$APP"
spctl -a -vv -t exec "$APP"
spctl -a -vv -t open --context context:primary-signature "$DMG"

# --- update feed ------------------------------------------------------------------------
# Sign the stapled DMG with the Sparkle key in the login Keychain and write the appcast that
# make publish attaches to the GitHub release, where SUFeedURL (…/releases/latest/download/appcast.xml) finds it.
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
TAG="v$VERSION"
DOWNLOAD="https://github.com/$GITHUB_REPO/releases/download/$TAG/$(basename "$DMG")"
SIG="$("$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" "$DMG")"   # sparkle:edSignature="…" length="…"
[[ "$SIG" == *edSignature* ]] || { echo "sign_update failed: $SIG" >&2; exit 1; }
APPCAST="$DIST/appcast.xml"
cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$APP_NAME</title>
    <link>https://adro.rocks/lento</link>
    <description>Updates for $APP_NAME.</description>
    <language>en</language>
    <item>
      <title>$APP_NAME $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_MACOS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$GITHUB_REPO/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p>$APP_NAME $VERSION. <a href="https://github.com/$GITHUB_REPO/releases/tag/$TAG">What's new</a></p>]]></description>
      <enclosure url="$DOWNLOAD" type="application/octet-stream" $SIG />
    </item>
  </channel>
</rss>
XML
xmllint --noout "$APPCAST"
shasum -a 256 "$DMG" | tee "$DMG.sha256"

echo
echo "==> Done: $DMG  (submission $SUB_ID)"
echo "    Feed: $APPCAST. Publish with: make publish"
