# AI, bring your own

Lento has no AI service of its own, no API keys built in and no backend. Without a provider, every AI
feature stays hidden and Lento works exactly the same.

## What it adds

- **Key points** (⇧⌘K, or the sparkle in the article bar): a few short points about the article.
- **Priority**: sorts a list's unread articles by how likely you are to want them, each with a
  short reason ("You read most Swift posts").
- **Describe a Smart Feed**: write what you want in a sentence and Lento drafts the rule.
- **Today so far**: a short brief of the day at the top of Today, with the day's main stories, the
  feeds each comes from (click one to open the article), and what each update added ("Since
  2:10 PM"). See below.

Results are kept, so nothing is asked for, or paid for, twice.

## Providers

Settings › AI: Anthropic, OpenAI, Google, OpenRouter, Ollama (on your Mac or your network), or any
OpenAI-compatible service with its own address. Pick a model or keep the suggested one.

- **Keys** are stored in your Mac's Keychain, never in Lento's settings or library, and never logged.
  Remove them all from Settings › AI.
- **Requests go straight** from Lento to the provider you picked. Nothing passes through any server
  of Lento's (there isn't one).
- **A monthly limit** (300 requests by default, 0 for none) keeps a mistake from running up a bill.
- **Ollama** keeps everything on your machine: no key, no account, nothing leaves your network.
- **Apple Intelligence** (macOS 26 or later, on Macs that support it) runs Apple's on-device model:
  no key, no account, no cost, works offline, and nothing leaves your Mac. Settings › AI suggests it
  when it's ready, and says plainly when it isn't (turned off in System Settings › Apple Intelligence
  & Siri, still downloading, or a Mac that can't run it). On macOS 15 it isn't offered.

### Apple Intelligence's small model

The on-device model reads about 4,000 tokens at a time, so Lento sends it less per request:

- **Key points** for a long article are made in up to four parts, then combined.
- **Priority** ranks 12 articles per request instead of 15.
- **Today so far** sends up to 12 new articles per update (instead of 40), with shorter first lines;
  if they still don't fit, it sends fewer and leaves the rest for the next update.

Lento asks it for structured answers (Apple's guided generation) rather than free text, so every
answer can be read: the model fills in a fixed shape for key points, Priority scores, Today so far
and Describe a Smart Feed. For Smart Feeds it fills in plain parts (topic words, words to leave out,
feeds, time, reading time, unread, starred) and Lento keeps only what your sentence actually says,
since a small model tends to fill in more than it was asked.

It's fast. On this Mac, over several runs: key points about 5 to 8 seconds, Describe a Smart Feed
about 2 seconds (every one of 20 tries gave a rule, and 19 of them matched the sentence exactly),
ranking about 115 articles about 40 seconds, and a Today so far update of 15 articles about 4
seconds. With qwen3:4b on Ollama: about 2½ minutes for a brief, 100 seconds per 15 articles for
Priority. Apple's model turns down some content, such as song lyrics and poems; when it does, Lento
says so and nothing changes. Larger hosted models write better key points for long articles.

## What is sent

Before the first request, Lento shows you what it is about to send.

| Feature | Sent to the provider |
|---|---|
| Key points | The article's title and text (cut at 60,000 characters) |
| Priority | The names of the feeds you open most, with counts; up to eight titles you read lately; the feed and title of each unread article in the list |
| Describe a Smart Feed | Your sentence, and the names of your feeds, collections and tags |
| Today so far | Once per article, when it first goes into a brief: its title, feed name and opening (up to 2,000 characters; 1,000 for Apple Intelligence), to write a two- or three-sentence digest kept on your Mac. Then, for each update: the brief so far and the new articles' titles, feed names and digests (up to 40) |

Nothing else: not your library, not your reading history beyond the above, not who you are. What the
provider does with requests is set by your account with them.

## Today so far

Today so far is an entry of its own at the top of Today, marked with Lento's sparkle. Open it like any
article. It reads as a written summary, not a list of headlines: a short paragraph on what the day
has been about, then each main story or subject in two to four sentences (what happened or what the
articles say, with the key facts and numbers), and a "Since 2:10 PM" paragraph for each update.
Stories are named by their subject (an essay, a poem, a release or the news), never "Top news".
Click a story's heading to open its main article, or a source below it to open that one; a "Today
so far" bar above the article (or ⌘[) goes back to the brief. Star it, listen to it, read it in
Reading mode; search finds it. The first time, it opens on Start Today's Brief and says what it
sends.

To write from what the articles say rather than their titles, Lento first writes a short digest of
each new article from its opening paragraphs, once, and keeps it on your Mac; each update writes the
brief from those digests. The brief sticks to what the articles say and says so when they disagree.

After that it keeps itself up to date: when a refresh brings new articles, it sends only those, with
the brief as it stands, and folds them in. It never sends the whole day again. The entry comes back
unread when it has something new.

- **How often**: Settings › AI › Update the brief: every hour, every 2 hours (the default), every 4
  hours, or only when you press Update (in the bar above the brief). It doesn't update by itself in
  Low Power Mode.
- **Which feeds**: all of them, or one collection (Settings › AI › Brief from). Muted and deleted
  articles are never sent; "Leave out articles I've read" skips those too. The briefs themselves are
  never sent, muted or counted as unread.
- **Size**: at most 40 articles per update, each as title, feed and digest. Digests are written a few
  articles per request (three at a time for Apple Intelligence), each from up to 2,000 characters of
  the article.
- **Each day is its own entry.** At midnight today's becomes "Brief · Tue, Dec 15", in This week,
  This month and on its day in the Calendar. Briefs are kept for a month; starred ones stay.
- **Delete** (⌫) removes that day's brief and stops it for the day; Feed › Today So Far brings it
  back.
- **Local models** work, slowly: with Ollama and qwen3:4b on an Apple silicon Mac, the first brief
  of 25 articles took about 2½ minutes, and an update with 6 new ones under a minute. The bar says it
  is working and the rest of Lento carries on.
