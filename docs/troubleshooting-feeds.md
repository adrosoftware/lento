# When a feed breaks

Feeds break all the time, almost always on the site's side. Lento keeps checking and tells you in
plain words what went wrong. Feeds with a problem show a small mark in the sidebar; Broken Feeds
(in Tidy Up, or ⌘P › Broken Feeds) lists them by kind, each with what to do.

| What Lento says | What it means | What you can do |
|---|---|---|
| Gone | The site's address no longer exists, or the feed's page returns "not found". | Find the site's new feed and use Change Address…, or unsubscribe. |
| Moved or no longer a feed | The address now shows a web page. | Lento looks for a feed on that page and offers it. Otherwise, Change Address…. |
| Blocked | The site turned Lento away (401, 403). It may need a subscription, or it blocks feed readers. | Try "Read as a browser" in Feed Settings. |
| Behind a bot check | The site answers with a challenge page (Cloudflare and similar) meant for people in a browser. | Try "Read as a browser". Some sites never let feed readers through. |
| Not responding | The site didn't answer within 20 seconds. | Nothing: Lento tries again on the next refresh. |
| Asked Lento to slow down | The site answered 429. | Nothing: Lento leaves that site alone for an hour. |

Lento tries https first and moves a feed to its https address when that works. A feed that has been
failing for a long time shows up in Tidy Up as broken, where you can remove it with an OPML backup.

## Read as a browser

Some sites refuse anything that doesn't look like a web browser. "Read as a browser" in Feed Settings
makes Lento ask for that feed with Safari's user agent (still adding `Lento/<version>` at the end).
It's off by default, and only for the feeds you turn it on for.

## Articles that look empty

Some feeds send only a line or a teaser. Lento usually notices and loads the full article from the
site; when it can't, the reader shows a card with Show Web Page and Open in Browser. "Load full
article" in Feed Settings forces it for a feed, and "Always open the website" shows the page instead.
