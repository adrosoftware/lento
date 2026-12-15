// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Pages people paste that have a feed at a known address: YouTube channels and playlists,
/// subreddits and Reddit users, Mastodon and Bluesky profiles. Worked out without fetching.
public enum FeedLinks {
    public static func feedURL(for page: URL) -> URL? {
        guard let rawHost = page.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : (rawHost.hasPrefix("m.") ? String(rawHost.dropFirst(2)) : rawHost)
        let parts = page.path.split(separator: "/").map(String.init)
        let query = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []

        if host == "youtube.com" || host == "music.youtube.com" {
            if parts.first == "feeds" { return nil }   // already a feed
            if let list = query.first(where: { $0.name == "list" })?.value, parts.first == "playlist" {
                return URL(string: "https://www.youtube.com/feeds/videos.xml?playlist_id=\(list)")
            }
            if parts.count >= 2, parts[0] == "channel", parts[1].hasPrefix("UC") {
                return URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(parts[1])")
            }
            if parts.count >= 2, parts[0] == "user" {
                return URL(string: "https://www.youtube.com/feeds/videos.xml?user=\(parts[1])")
            }
            return nil   // @handles and /c/ names need the page (see youTubeChannelID)
        }
        if host == "reddit.com" || host == "old.reddit.com" {
            if parts.count >= 2, parts[0] == "r" { return URL(string: "https://www.reddit.com/r/\(parts[1])/.rss") }
            if parts.count >= 2, parts[0] == "user" || parts[0] == "u" { return URL(string: "https://www.reddit.com/user/\(parts[1])/.rss") }
            if parts.isEmpty { return URL(string: "https://www.reddit.com/.rss") }
            return nil
        }
        if host == "bsky.app", parts.count == 2, parts[0] == "profile" {
            return URL(string: "https://bsky.app/profile/\(parts[1])/rss")
        }
        // Mastodon (and other fediverse servers that follow it): https://server/@name
        if parts.count == 1, parts[0].hasPrefix("@"), parts[0].count > 1, !parts[0].hasSuffix(".rss"),
           !["youtube.com", "tiktok.com", "medium.com", "threads.net", "x.com", "twitter.com", "instagram.com"].contains(host) {
            return URL(string: "https://\(rawHost)/\(parts[0]).rss")
        }
        return nil
    }

    /// Whether a page is a YouTube channel whose id must be read from the page (an @handle or /c/ name).
    public static func isYouTubeChannelPage(_ page: URL) -> Bool {
        let h = page.host?.lowercased() ?? ""
        return (h.hasSuffix("youtube.com")) && feedURL(for: page) == nil
            && (page.path.hasPrefix("/@") || page.path.hasPrefix("/c/"))
    }

    /// The channel id in a YouTube page's HTML.
    public static func youTubeChannelID(fromHTML html: String) -> String? {
        for pattern in [#"<meta itemprop="(?:identifier|channelId)" content="(UC[\w-]{20,})""#,
                        #""externalId":"(UC[\w-]{20,})""#, #""channelId":"(UC[\w-]{20,})""#,
                        #"youtube\.com/channel/(UC[\w-]{20,})"#] {
            if let r = html.range(of: pattern, options: .regularExpression) {
                let m = String(html[r])
                if let id = m.range(of: #"UC[\w-]{20,}"#, options: .regularExpression) { return String(m[id]) }
            }
        }
        return nil
    }
}
