# Building Lento

Lento is a Swift package with no Xcode project. You need macOS 15 or later and Xcode 16 or later
(Swift 6).

## Make targets

```sh
make build      # debug build: build/debug/Lento.app (ad-hoc signed)
make run        # build and open it
make dev        # rebuild and relaunch whenever a source file changes
make test       # unit tests (swift test)
make release    # universal build, Developer ID signature, DMG, notarize, staple, verify, appcast
make publish    # tag v<version>, GitHub release with the DMG and appcast.xml
make appstore   # Mac App Store .pkg; make appstore UPLOAD=1 also uploads it
make clean
```

`swift build` and `swift test` work on their own too. `scripts/bundle.sh` turns the build into an
app bundle; `scripts/release.sh` and `scripts/appstore.sh` do the signing.

## The code

| Folder | What's in it |
|---|---|
| `Sources/ReaderCore` | Models, feed parsing (FeedKit), HTML to text, discovery, OPML, Smart Feed rules, Tidy Up rules, mute and same-story rules, the fetcher. No UI. |
| `Sources/Storage` | SQLite through GRDB: migrations, queries, full-text search (FTS5), retention, the refresher, the Smart Feed SQL compiler. |
| `Sources/AI` | The provider-agnostic `AIProvider` interface, its adapters, and Keychain storage for keys. No UI. |
| `Sources/Lento` | The SwiftUI app (AppKit where SwiftUI falls short: keys, the Dock, window chrome). |
| `Resources` | Info.plist template, entitlements, privacy manifest, fonts, themes, the starter feeds, Readability. |
| `Tests` | Unit tests for parsing, storage, rules and the app model. |

`ReaderCore`, `Storage` and `AI` never import SwiftUI. Views take colours, spacing, type and motion
from the tokens in `Sources/Lento/Theme.swift`.

Every build is sandboxed (network client and user-selected files only), so the DMG and the Mac App
Store version behave the same.

## Your own signing settings

`Config/app.env` holds the app's public identity: name, bundle id, version, build number, minimum
macOS. Personal settings go in `Config/app.local.env`, which git ignores:

```sh
cp Config/app.local.env.example Config/app.local.env
```

Fill in your Team ID and Developer ID identity, then store notarization credentials in your
Keychain once:

```sh
xcrun notarytool store-credentials lento-notary --apple-id <your Apple ID> --team-id <TEAMID>
```

To build under your own name, change `BUNDLE_ID` in `Config/app.env` too.

## Releases

`make release` reads the version from `Config/app.env` (or `make release VERSION=1.1.0`), raises
the build number by one, and writes a notarized, stapled `dist/Lento-<version>.dmg`, its SHA-256,
and `dist/appcast.xml`, the update feed.

Then commit the build number, push, write `docs/releases/<version>.md`, and run `make publish`. It
tags `v<version>`, pushes only that tag, and creates the GitHub release with the DMG, the checksum in
the notes and `appcast.xml`. It needs `gh auth login`.

## Updates (Sparkle)

The DMG build updates itself with [Sparkle](https://sparkle-project.org). The Mac App Store build
doesn't include Sparkle at all: `scripts/appstore.sh` builds with `LENTO_APPSTORE=1`, which
`Package.swift` reads, and the code checks `canImport(Sparkle)`. Debug builds include the framework
but have no feed address, so the updater stays off.

- **Feed**: `SUFeedURL` is `https://adro.rocks/lento/appcast.xml`. That address redirects to
  `https://github.com/adrorocker/lento/releases/latest/download/appcast.xml`, the appcast attached to
  the newest release, so the feed can move later without a new app. Sparkle follows HTTPS redirects.
  Each appcast's enclosure points at that release's DMG on GitHub.
- **Signing**: updates are signed with an EdDSA key. The public half is `SPARKLE_PUBLIC_KEY` in
  `Config/app.env` (and `SUPublicEDKey` in the app); the private half lives only in the login
  Keychain, under the account `SPARKLE_ACCOUNT`, made with Sparkle's `generate_keys`. Back it up:
  `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account lento -x <file>`, kept somewhere
  safe and offline. Without it, no copy of Lento in the world can be updated again.
- **Sandbox**: Lento stays sandboxed. The release build turns on Sparkle's installer launcher service
  (`SUEnableInstallerLauncherService`) and adds the two `mach-lookup` exceptions it needs
  (`<bundle id>-spks`, `-spki`) to its entitlements. `scripts/bundle.sh` signs Sparkle's helpers,
  then the framework, then the app.
- **Your own fork** must use its own key and feed: run `generate_keys --account <name>`, then change
  `SPARKLE_PUBLIC_KEY`, `SPARKLE_ACCOUNT`, `SPARKLE_FEED_URL` and `GITHUB_REPO` along with `BUNDLE_ID`.

`make appstore` signs with Apple Distribution through the Apple Account in Xcode › Settings ›
Accounts, or an App Store Connect API key (`ASC_KEY_ID` and `ASC_ISSUER_ID` in
`Config/app.local.env`, with the `.p8` file in `~/.appstoreconnect/private_keys/`).
