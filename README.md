<p align="center">
  <img src="docs/images/lento-icon.png" width="128" height="128" alt="Lento icon">
</p>

<h1 align="center">Lento</h1>

<p align="center">A calm RSS reader for the Mac.</p>

<p align="center">
  <img src="docs/images/lento-light.png" alt="Lento showing a collection, its articles and an article in the reader">
</p>

Lento is a native macOS app for following the sites you like and reading them without the noise.
There's no account, no tracking and no server: your feeds and articles stay on your Mac. It has the
quiet look of [Poiesis](https://getpoiesis.com), works fully without AI, and only shows AI features
if you connect a provider of your own.

## Features

- **Today, This week, This month and a Calendar** to read by day, plus Starred.
- **Collections and tags**: nested collections with drag and drop, tags on feeds and articles.
- **Smart Feeds**: saved rules (words, author, feed, collection, tag, date, unread, starred, audio,
  reading time) that can be combined, or written as a plain sentence when AI is set up.
- **Reader or web page**, chosen per feed, with full text for feeds that only send a teaser.
  **Reading mode** (⌘.) shows only the text in one quiet column.
- **Mute** words, names or links, everywhere or for one feed.
- **Same story once**: when several feeds carry the same story, it's listed once.
- **Listen**: read an article aloud with the voices built into macOS.
- **Notifications**, grouped per feed, only for the feeds and Smart Feeds you choose.
- **Paste a link to subscribe**, including YouTube channels, subreddits, Mastodon and Bluesky profiles.
- **Broken feeds** explained in plain words, with a fix when there is one. **Tidy Up** finds feeds
  you never read, feeds that went quiet and duplicates.
- **Your own AI, optional**: key points for an article, sorting by priority, and Smart Feeds from a
  sentence, with Anthropic, OpenAI, Google, OpenRouter, Ollama or any OpenAI-compatible service.
- RSS, Atom, JSON Feed and podcasts; OPML import and export; full-text search; ⌘P for everything;
  light and dark, and Poiesis themes.

## Install

Lento needs **macOS 15 Sequoia or later**.

Download the notarized DMG from the [latest release](https://github.com/adrosoftware/lento/releases/latest),
open it and drag Lento to Applications. A Mac App Store version is coming. More at
[adro.rocks/lento](https://adro.rocks/lento).

## Updates

The DMG version checks for updates once a day and asks before installing; Settings › General ›
Updates turns that off or makes it install on its own, and Lento › Check for Updates… looks right
away. Updates are signed, and the App Store version is updated by the App Store.

## Documentation

Start with [Getting started](docs/getting-started.md). Everything else is in [docs/](docs/README.md):

- [Organizing](docs/organizing.md): collections, tags, Smart Feeds, mute, same story once
- [Reading](docs/reading.md): reader and web, Reading mode, keyboard, Listen
- [Keyboard shortcuts](docs/keyboard-shortcuts.md)
- [Notifications](docs/notifications.md)
- [AI, bring your own](docs/ai.md)
- [When a feed breaks](docs/troubleshooting-feeds.md)
- [Privacy](docs/privacy.md)
- [For site owners](docs/for-site-owners.md): how Lento fetches your feed
- [Building Lento](docs/building.md)

## Keyboard

| Key | Does |
|---|---|
| j / k or ↓ / ↑ | Next / previous article |
| Space | Next unread (scrolls the article first when it has the keyboard) |
| → or Return, then ← | Give the keyboard to the article, and back to the list |
| s, m, t, o, w | Star, mark read, tag, open in browser, reader or web page |
| ⌘. | Reading mode |
| ⌘P / ⌘K | Everything / search |
| ⇧⌘L | Listen |

The full list is in [Keyboard shortcuts](docs/keyboard-shortcuts.md).

## Build from source

You need Xcode 16 or later (Swift 6).

```sh
make build     # debug build: build/debug/Lento.app
make run       # build and open it
make dev       # rebuild and relaunch on every change
make test      # unit tests
```

`make release` (signed, notarized DMG) and `make appstore` need your own signing settings in
`Config/app.local.env`, which is not tracked. See [Building Lento](docs/building.md).

## Contributing

Issues and pull requests are welcome; please open an issue before anything bigger than a fix. See
[CONTRIBUTING.md](CONTRIBUTING.md).

## License

Lento is licensed under the [Mozilla Public License 2.0](LICENSE). Third-party code and fonts are
listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

© 2026 Adro Morelos
