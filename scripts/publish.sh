#!/usr/bin/env bash
# Publish what make release built: tag v<VERSION> on HEAD, push the tag, and create the GitHub
# release with the notarized DMG, its checksum and appcast.xml (the update feed Sparkle reads,
# through https://adro.rocks/lento/appcast.xml → …/releases/latest/download/appcast.xml).
#
#   make publish
#
# Needs: gh signed in (gh auth login), a clean tree, HEAD pushed, and docs/releases/<VERSION>.md.
set -euo pipefail
cd "$(dirname "$0")/.."
source Config/app.env
TAG="v$VERSION"
DMG="dist/$APP_NAME-$VERSION.dmg"
APPCAST="dist/appcast.xml"
NOTES="docs/releases/$VERSION.md"

gh auth status >/dev/null 2>&1 || { echo "gh isn't signed in. Run: gh auth login" >&2; exit 1; }
[[ -f "$DMG" && -f "$APPCAST" ]] || { echo "Run make release first." >&2; exit 1; }
[[ -f "$NOTES" ]] || { echo "Write the release notes first: $NOTES" >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first (the tag goes on HEAD)." >&2; exit 1; }
git fetch -q origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse '@{u}')" ]] || { echo "Push HEAD first." >&2; exit 1; }
grep -q "<sparkle:version>$BUILD</sparkle:version>" "$APPCAST" || { echo "$APPCAST isn't for build $BUILD. Run make release." >&2; exit 1; }
xcrun stapler validate "$DMG" >/dev/null

SUM="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
BODY="$(mktemp)"
{ cat "$NOTES"; printf '\n---\n\nSHA-256 of `%s`:\n\n```\n%s\n```\n' "$(basename "$DMG")" "$SUM"; } > "$BODY"

git tag -a "$TAG" -m "$APP_NAME $VERSION ($BUILD)"
git push origin "refs/tags/$TAG"
gh release create "$TAG" "$DMG" "$APPCAST" --repo "$GITHUB_REPO" \
  --title "$APP_NAME $VERSION" --notes-file "$BODY" --latest
rm -f "$BODY"
echo "==> https://github.com/$GITHUB_REPO/releases/tag/$TAG"
