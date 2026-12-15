# Building Lento

Lento is a Swift package with no Xcode project. You need macOS 15 or later and Xcode 16 or later
(Swift 6).

## Make targets

```sh
make build      # debug build: build/debug/Lento.app (ad-hoc signed)
make run        # build and open it
make dev        # rebuild and relaunch whenever a source file changes
make test       # unit tests (swift test)
make release    # universal build, Developer ID signature, DMG, notarize, staple, verify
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
the build number by one, and writes a notarized, stapled `dist/Lento-<version>.dmg`.

`make appstore` signs with Apple Distribution through the Apple Account in Xcode › Settings ›
Accounts, or an App Store Connect API key (`ASC_KEY_ID` and `ASC_ISSUER_ID` in
`Config/app.local.env`, with the `.p8` file in `~/.appstoreconnect/private_keys/`).
