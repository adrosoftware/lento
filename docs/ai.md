# AI, bring your own

Lento has no AI service of its own, no API keys built in and no backend. Without a provider, every AI
feature stays hidden and Lento works exactly the same.

## What it adds

- **Key points** (⇧⌘K, or the sparkle in the article bar): a few short points about the article.
- **Priority**: sorts a list's unread articles by how likely you are to want them, each with a
  short reason ("You read most Swift posts").
- **Describe a Smart Feed**: write what you want in a sentence and Lento drafts the rule.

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

Nothing else: not your library, not your reading history beyond the above, not who you are. What the
provider does with requests is set by your account with them.
