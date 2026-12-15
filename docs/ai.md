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
## What is sent

Before the first request, Lento shows you what it is about to send.

| Feature | Sent to the provider |
|---|---|
| Key points | The article's title and text (cut at 60,000 characters) |
| Priority | The names of the feeds you open most, with counts; up to eight titles you read lately; the feed and title of each unread article in the list |
| Describe a Smart Feed | Your sentence, and the names of your feeds, collections and tags |
| Today so far | The brief so far, and for each article that arrived since the last update (up to 40): its title, feed name and first 240 characters |

Nothing else: not your library, not your reading history beyond the above, not who you are. What the
provider does with requests is set by your account with them.

## Today so far

Today so far is an entry of its own at the top of Today, marked with Lento's sparkle. Open it like any
article: the day's headline, the main stories as sections with links to the articles they come from
(a link opens that article in Lento), and a "Since 2:10 PM" section for each update. Star it, listen
to it, read it in Reading mode; search finds it. The first time, it opens on Start Today's Brief and
says what it sends.

After that it keeps itself up to date: when a refresh brings new articles, it sends only those, with
the brief as it stands, and folds them in. It never sends the whole day again. The entry comes back
unread when it has something new.

- **How often**: Settings › AI › Update the brief: every hour, every 2 hours (the default), every 4
  hours, or only when you press Update (in the bar above the brief). It doesn't update by itself in
  Low Power Mode.
- **Which feeds**: all of them, or one collection (Settings › AI › Brief from). Muted and deleted
  articles are never sent; "Leave out articles I've read" skips those too. The briefs themselves are
  never sent, muted or counted as unread.
- **Size**: at most 40 articles per update, each as title, feed and first lines, so one update stays
  around 4,000 tokens before the answer.
- **Each day is its own entry.** At midnight today's becomes "Brief · Tue, Dec 15", in This week,
  This month and on its day in the Calendar. Briefs are kept for a month; starred ones stay.
- **Delete** (⌫) removes that day's brief and stops it for the day; Feed › Today So Far brings it
  back.
- **Local models** work, slowly: with Ollama and qwen3:4b on an Apple silicon Mac, the first brief
  of 25 articles took about 2½ minutes, and an update with 6 new ones under a minute. The bar says it
  is working and the rest of Lento carries on.
