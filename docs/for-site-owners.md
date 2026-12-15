# For site owners

Lento is a feed reader for the Mac. Each copy runs on someone's own computer and fetches feeds
directly; there's no central crawler.

## How Lento identifies itself

For feeds, feed discovery and site icons:

```
Lento/1.0.0 (Macintosh; macOS 26.3; +https://adro.rocks/lento)
```

For article pages (when a feed sends only a teaser and Lento loads the page for its text) and in Web
mode, Lento uses Safari's own user agent with `Lento/<version>` appended, so you get your normal
page and can still see who is asking. A reader can turn on "Read as a browser" for a feed that blocks
readers; that uses the same Safari-plus-Lento string.

## How often it asks

- Every 30 minutes by default while the app is open (people can make it less often), and when they
  press Refresh.
- **Conditional GET**: Lento sends `If-None-Match` and `If-Modified-Since` with the `ETag` and
  `Last-Modified` you gave last time. A `304 Not Modified` costs you almost nothing.
- At most six feeds at a time, across all sites.
- **429 is respected**: after a `429 Too Many Requests`, Lento leaves your host alone for an hour.

## How to look good in Lento

- **Send the full article** in `content:encoded` (RSS), `content` (Atom) or `content_html` (JSON
  Feed). With a teaser only, Lento has to load your page and extract the text.
- **Use absolute URLs** for links and images, or set `xml:base` / a proper `<link>`. Relative URLs
  are resolved against the item's link, which isn't always what you meant.
- **Give every item a date** (`pubDate`, `published`/`updated`, `date_published`) and a stable `guid`
  or `id`, so updates don't show up as new articles.
- **Put an author** on items (`dc:creator`, `author`).
- **Mark up images** with `<figure>` and `<figcaption>` for captions; give them `alt` text.
- **Link your feed** from your pages with `<link rel="alternate" type="application/rss+xml">` so
  people can subscribe by pasting your home page.
- **Don't block feed readers** behind a bot check on your feed address. If you must, let requests
  whose user agent starts with `Lento/` through.

Questions or problems: [open an issue](https://github.com/adrosoftware/lento/issues).
