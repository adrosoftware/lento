# Contributing to Lento

Thanks for helping. Lento aims to stay small, fast and calm, so the bar for new features is high and
the bar for fixes and polish is low.

- **Discuss first** for anything bigger than a fix: open an issue describing the problem before you
  write code.
- **Build and test**: `make build` and `make test` must pass. Add a test for any change to parsing,
  storage, Smart Feed rules or Tidy Up.
- **Keep the layers apart**: `ReaderCore`, `Storage` and `AI` never import SwiftUI.
- **Design**: views take colors, spacing, corners, type and motion from the tokens in
  `Sources/Lento/Theme.swift`; no hard-coded values in views.
- **Privacy**: no analytics, no tracking, no third-party services. AI stays opt-in and
  bring-your-own; never log or persist API keys outside the Keychain.
- **Commits and pull requests**: write plain descriptions of the change.
- **License**: by contributing you agree your contribution is licensed under the MPL 2.0. New source
  files start with the MPL notice used in the existing files.
