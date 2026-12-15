# Organizing

## Collections

Collections hold feeds, and can hold other collections. Drag feeds and collections in the sidebar to
move them. Right-click a collection to rename it, change its icon or delete it; deleting a collection
moves its feeds to Unsorted. New feeds land in Unsorted unless you pick a collection when you add them.

Selecting a collection lists the articles of every feed in it and in the collections inside it.

## Tags

Tags go on feeds (every article from the feed has the tag) or on single articles (t, or Tags… in the
Article menu). Picking several tags in the sidebar lists articles with all of them, or any of them.

## Smart Feeds

A Smart Feed is a saved search that stays up to date. Make one with ⌥⌘N, from ⌘P, or with "Save as
Smart Feed" after a search. A rule can look at:

- words in the title or the text, the author;
- the feed, a collection, a tag;
- the date (in the last days, before or after a date);
- unread, starred, audio, reading time;
- another Smart Feed (in it, or not in it), so rules build on each other.

Text rules (title or text, title, text, author, link) can match:

- **contains word**: whole words only, so "AI" finds "AI" and "AI-powered" but not "Air", "said"
  or "Thai". Several words are a phrase ("machine learning"); commas list alternatives
  ("AI, machine learning" matches either). New text rules start here.
- **doesn't contain word**: the opposite, e.g. title contains word "AI" and doesn't contain word
  "Airbnb".
- **contains text** / **doesn't contain text**: any part of a word, as Smart Feeds made before 1.0.2
  keep doing.
- **begins with**, **is**.
- **matches pattern**: a regular expression, for advanced rules. A pattern that isn't valid is marked
  and matches nothing.

**Aa** next to a text rule matches case: with it on, "AI" doesn't match "ai". The sheet shows how
many articles the rule matches as you edit.

Rules combine with all / any, and groups nest. With AI set up you can also describe a Smart Feed in a
sentence ("long reads about design from the last week") and Lento drafts the rule for you to check.
Each Smart Feed can send a notification when something new matches it.

## Mute

Mute hides articles you never want to see, without deleting them. Add a word, a name or a link in
Settings › Reading › Muted (every feed) or in a feed's Feed Settings (that feed only), and choose
where it looks: title or text, title, author, or link. Muted articles disappear from lists, the
calendar, the unread count and notifications. Search still finds them, and "Show muted articles"
brings them back into the lists.

A mute matches the same way as a Smart Feed text rule: contains word (the default: "AI" hides
"AI" but not "Air"; commas for several, such as `AI, crypto`), contains text (any part of a word),
begins with, is, or matches pattern. Aa makes it match case. While you type, the editor says how many
articles it would hide. Each muted term shows how it matches. Mutes made before 1.0.2 keep matching
any part of a word.

## Same story once

When several feeds carry the same story (the same link, ignoring tracking bits, or nearly the same
headline within three days), the list shows it once with a small +1 or +2. The article says where
else it ran, and each name opens that copy. Opening the story marks its copies read. Turn it off in
Settings › Reading › Lists. A single feed's list is never folded.

## Tidy Up

Tidy Up, at the bottom of the sidebar when there's something to do, lists feeds you never or rarely
read, feeds that went quiet or broke, and feeds you subscribed to twice. Removing feeds writes an
OPML backup first and can be undone. Settings for how long to keep read articles are there too; by
default Lento keeps everything.
