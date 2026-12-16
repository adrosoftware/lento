# Lento in the Mac App Store: listing

Text to paste into App Store Connect for rocks.adro.lento. Nothing here is secret.

## App information

- **Name:** Lento: RSS Reader
- **Subtitle** (30 max): Calm feeds, read on your Mac
- **Bundle ID:** rocks.adro.lento
- **SKU:** lento-mac (internal only; never shown in the store, and it stays when iOS is added)
- **Primary category:** News
- **Secondary category:** Productivity
- **Price:** Free
- **Copyright:** © 2026 Adro Morelos
- **Support URL:** https://adro.rocks/lento
- **Marketing URL:** https://adro.rocks/lento
- **Privacy Policy URL:** https://adro.rocks/lento/privacy

## Promotional text (170 max)

A quiet feed reader for the Mac. Follow sites you love, read them in a clean reader, search everything, and get a brief of your day. No account, no tracking.

## Description

Lento is a calm, native feed reader for the Mac. Follow the sites, blogs and newsletters you care about with RSS, Atom or JSON Feed, and read them at your own pace, without an algorithm, an account or ads.

READ IN PEACE
- A clean reader with your choice of type, size and line length.
- Full articles for feeds that only send a summary, loaded from the site.
- Reading mode for one centred column, and Listen to have articles read aloud.
- Light and dark appearance, and themes.

STAY ORGANIZED
- Today, This week and This month, a calendar of past days, and Starred.
- Collections and tags, Smart Feeds that gather articles by rule, and mutes for topics you'd rather not see.
- One story once, even when several feeds carry it.

FIND ANYTHING
- Search every article's title and full text with ⌘K, with the matching passage shown.
- Find in the open article with ⌘F, even with a typo.

TODAY SO FAR (OPTIONAL AI)
- A written brief of the day's articles, by topic, with links to every story.
- Key points for a long article, and a Priority sort.
- Use Apple Intelligence on your Mac, a local model with Ollama, or your own account with Anthropic, OpenAI, Google or OpenRouter. AI is off until you turn it on, and Lento asks before anything is sent.

PRIVATE BY DESIGN
- No account, no analytics, no ads. Your library stays on your Mac.
- Import and export your feeds as OPML at any time.

Lento needs macOS 15 Sequoia or later. Apple Intelligence needs macOS 26 and a Mac that supports it.

## Keywords (100 max)

rss,feed,reader,atom,news,blog,newsletter,opml,reading,articles,calm,offline,private,brief

## What's new in this version (1.0.3)

Use the text of docs/releases/1.0.3.md.

## App Privacy

**Data Not Collected.** Lento has no server of its own and the developer receives nothing.

What App Store Connect's questions are about, for reference:
- Lento downloads the feeds, icons and article pages the user chooses, straight from those sites.
- AI is optional. With a hosted provider, article text goes straight from the user's Mac to the provider the user chose, under the user's own account and key, after a consent alert that names the provider. Apple's guidance counts data sent to a service the user signs up for and controls as not collected by the developer.
- No tracking, no third-party SDKs for analytics or ads. PrivacyInfo.xcprivacy is in the app.

## Age rating

Answer **None** to every content question (no violence, sexual content, profanity, drugs, gambling, horror or medical content made by the app).

- Unrestricted web access: **Yes.** Lento shows articles and web pages from any feed the user adds, and has a Web view of the article's page. This sets the rating to 17+ in the current questionnaire; that's expected for feed readers and browsers.
- User-generated content, messaging, contests: **No.**

## Export compliance

Uses only HTTPS through Apple's networking, which is exempt. `ITSAppUsesNonExemptEncryption` is `NO` in Info.plist, so App Store Connect asks nothing.

## Notes for App Review

Lento is a feed (RSS/Atom) reader. No account or sign-in is needed.

To try it:
1. On first launch, pick some starter feeds in the welcome screens, or press + and add a feed address such as https://www.nasa.gov/feeds/iotd-feed/.
2. Articles appear in Today. Select one to read it. ⌘K searches all articles; ⌘F finds text in the open article.

AI features are optional and off by default:
- On a Mac with Apple Intelligence, Settings › AI › Provider › Apple Intelligence runs on the device, with no key.
- Hosted providers (Anthropic, OpenAI, Google, OpenRouter, or a custom OpenAI-compatible server) need the user's own API key. Before one is chosen, an alert says what is sent and to whom, and the feature asks again before its first use.

The app allows arbitrary network loads (NSAllowsArbitraryLoads) because feeds are addresses the user chooses and many are still served over plain http. Lento tries https first and keeps the https address when the site has one.

Open at login uses SMAppService and is off until the user turns it on.

## Screenshots

In screenshots/, 2880 × 1800, from a demo library of the developer's own feeds (adro.rocks and Raven Shelf) and U.S. government feeds (NASA, NOAA), which are in the public domain:

1. 1-reader.png: the reader with a NASA image.
2. 2-today-so-far.png: Today so far, written by Apple Intelligence on the Mac.
3. 3-search.png: ⌘K full-text search.
4. 4-reading-mode.png: reading mode with the developer's piece "The Monochrome" on Raven Shelf.
5. 5-dark.png: dark appearance.
