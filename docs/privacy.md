# Privacy

- **No account.** Lento has nothing to sign up for.
- **No tracking or analytics.** Lento doesn't count, measure or report anything about how you use it.
- **No server.** Lento talks only to the sites you subscribe to (for feeds, pages, pictures and site
  icons), the update feed (DMG version only), and, if you set one up, the AI provider you chose.
- **Your library stays on your Mac**, in one SQLite file inside Lento's sandboxed container.
- **AI is opt-in**, with your own provider and key; keys live in the Keychain. See [AI](ai.md) for
  exactly what each feature sends. With Apple Intelligence (macOS 26 or later), the model runs on
  your Mac and nothing is sent anywhere.
- **Updates**: the DMG version asks GitHub once a day whether there's a new version (which
  sends your IP address, macOS version and Lento's version, like any web request). Turn it off in
  Settings › General › Updates.
- **Listen** uses the voices built into macOS; nothing leaves your Mac.
- **Sandboxed.** Lento can reach the network and the files you pick (for OPML), nothing else.

What the sites you follow see: Lento's user agent (see [For site owners](for-site-owners.md)) and
your IP address, like any browser or reader. Pages shown in Web mode behave like Safari: the site's
own scripts and cookies run there.
