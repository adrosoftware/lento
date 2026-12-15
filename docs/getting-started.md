# Getting started

## Install

Lento needs macOS 15 Sequoia or later. Download the DMG from the
[latest release](https://github.com/adrosoftware/lento/releases/latest), open it and drag Lento to
Applications. The app is notarized by Apple, so it opens without warnings, and it keeps itself up
to date (Settings › General › Updates).

## The first feeds

The first time Lento opens, a short welcome lets you pick a few starter feeds by topic (each topic
becomes a collection) or skip them. You can see it again from ⌘P › Show Welcome.

To add a feed later, press ⌘N (or the + at the top of the sidebar) and paste an address. Lento
understands:

- a feed address (RSS, Atom, JSON Feed, podcasts);
- a site's home page, where it looks for the feed the site offers;
- YouTube channels, @handles and playlists; subreddits and Reddit users; Mastodon and Bluesky profiles.

When a site offers several feeds (posts, comments, a podcast), Lento lists them and you pick one. You
can also paste an address straight into ⌘P and choose "Subscribe to …".

Already use another reader? Export an OPML file from it and import it in Settings › General ›
Subscriptions, or drop the file on Lento's window. Collections come across as collections.

## The window

- **Sidebar**: Today, This week, This month, the Calendar, Starred, your Smart Feeds, collections
  and tags. Smart Feeds sit at the top by default; Settings › Appearance moves them to the bottom.
  ⌃⌘S hides the sidebar. In a narrow window it steps aside on its own.
- **List**: the articles of what you picked, newest first. The ⋯ menu sorts oldest first or shows
  only unread. The calendar button shows the list by day.
- **Reader**: the article. The bar above it switches between Reader and the Web page, stars, marks
  read, listens, shares and opens the original.

Lento checks for new articles every 30 minutes while it runs (Settings › General) and on ⌘R.

## Where your library lives

Everything is in one SQLite file in Lento's container:
`~/Library/Containers/rocks.adro.lento/Data/Library/Application Support/Lento/`. Settings › General ›
Library folder › Show opens it. To start over, use Settings › General › Reset Lento.
