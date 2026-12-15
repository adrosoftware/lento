// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

@Suite struct MuteTests {
    @Test func matchesByField() {
        let any = MuteRule(term: "Crypto")
        #expect(any.matches(feedID: 1, title: "Why crypto fell", preview: "", author: nil, url: nil))
        #expect(any.matches(feedID: 1, title: "Markets", preview: "…and CRYPTO too", author: nil, url: nil))
        #expect(!any.matches(feedID: 1, title: "Markets", preview: "", author: "Crypto Kid", url: nil))
        #expect(MuteRule(term: "kid", field: .author).matches(feedID: 1, title: "", preview: "", author: "Crypto Kid", url: nil))
        #expect(MuteRule(term: "/sport/", field: .link).matches(feedID: 1, title: "", preview: "", author: nil, url: "https://bbc.co.uk/sport/x"))
        #expect(!MuteRule(term: "  ").matches(feedID: 1, title: "anything", preview: "", author: nil, url: nil))
        let one = MuteRule(term: "deal", feedID: 2)
        #expect(!one.matches(feedID: 1, title: "Big deal", preview: "", author: nil, url: nil))
        #expect(one.matches(feedID: 2, title: "Big deal", preview: "", author: nil, url: nil))
    }

    @Test func hidesAndShowsAgainInTheStore() throws {
        let s = try FeedStore.inMemory()
        let a = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let b = try s.addFeed(url: "https://b.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: a, items: [
            ParsedItem(guid: "1", title: "Football results", url: "https://a.example/sport/1", content: "<p>Goals</p>"),
            ParsedItem(guid: "2", title: "A 100% sure thing", url: "https://a.example/2", content: "<p>Words</p>"),
            ParsedItem(guid: "3", title: "Quiet news", url: "https://a.example/3", content: "<p>Words</p>"),
        ])
        _ = try s.upsertItems(feedID: b, items: [ParsedItem(guid: "1", title: "Football abroad", url: "https://b.example/1", content: "")])
        #expect(s.articles(ArticleQuery(source: .all)).count == 4)

        let m = try s.addMute(MuteRule(term: "football", feedID: a))
        try s.applyMutes()
        #expect(s.articles(ArticleQuery(source: .all)).map(\.title).sorted() == ["A 100% sure thing", "Football abroad", "Quiet news"])
        #expect(s.articles(ArticleQuery(source: .all, includeMuted: true)).count == 4)

        try s.addMute(MuteRule(term: "100%"))
        try s.applyMutes()
        #expect(s.articles(ArticleQuery(source: .all)).map(\.title).sorted() == ["Football abroad", "Quiet news"])
        #expect(s.mutedCount() == 2)

        // New articles are checked as they arrive.
        _ = try s.upsertItems(feedID: a, items: [ParsedItem(guid: "4", title: "More football", url: "https://a.example/4", content: "")])
        #expect(!s.articles(ArticleQuery(source: .all)).contains { $0.title == "More football" })

        try s.deleteMute(m)
        try s.applyMutes()
        #expect(s.articles(ArticleQuery(source: .all)).count == 4)
    }
}

@Suite struct SameStoryTests {
    func item(_ id: Int64, feed: Int64, _ title: String, url: String? = nil, hoursAgo: Double = 0) -> ArticleSummary {
        ArticleSummary(id: id, feedID: feed, feedTitle: "F\(feed)", title: title, preview: "", url: url,
                       date: Date(timeIntervalSince1970: 1_800_000_000 - hoursAgo * 3600), read: false, starred: false)
    }

    @Test func linkKeysDropTrackingBits() {
        #expect(StoryGroups.linkKey("https://www.example.com/news/a/?utm_source=x&id=3#top") == "example.com/news/a?id=3")
        #expect(StoryGroups.linkKey("http://example.com/news/a") == "example.com/news/a")
        #expect(StoryGroups.linkKey("https://example.com/") == nil)
    }

    @Test func foldsTheSameLinkAndHeadline() {
        let list = [
            item(1, feed: 1, "Storm closes every school in the north", url: "https://news.example/storm?utm_source=rss"),
            item(2, feed: 2, "Something else entirely happened today", url: "https://other.example/a"),
            item(3, feed: 3, "Storm closes schools", url: "https://www.news.example/storm/"),
            item(4, feed: 4, "Storm closes every school in the north!", url: "https://agency.example/x"),
            item(5, feed: 1, "Storm closes every school in the north", url: "https://news.example/storm-2"),   // same feed: kept
            item(6, feed: 5, "Storm closes every school in the north", url: "https://late.example/x", hoursAgo: 24 * 10), // too old
        ]
        let r = StoryGroups.collapse(list)
        #expect(r.kept.map(\.id) == [1, 2, 5, 6])
        #expect(r.copies[1]?.map(\.id) == [3, 4])
    }

    @Test func shortOrDifferentHeadlinesStayApart() {
        #expect(!StoryGroups.sameTitle(StoryGroups.titleWords("Apple news"), StoryGroups.titleWords("Apple news")))
        #expect(!StoryGroups.sameTitle(StoryGroups.titleWords("Storm closes every school in the north"),
                                       StoryGroups.titleWords("Storm closes every school in the south")))
    }
}

@Suite struct FeedLinkTests {
    func f(_ s: String) -> String? { FeedLinks.feedURL(for: URL(string: s)!)?.absoluteString }

    @Test func knownPagesBecomeFeeds() {
        #expect(f("https://www.youtube.com/channel/UCabcdefghijklmnopqrstuv") == "https://www.youtube.com/feeds/videos.xml?channel_id=UCabcdefghijklmnopqrstuv")
        #expect(f("https://www.youtube.com/playlist?list=PL123") == "https://www.youtube.com/feeds/videos.xml?playlist_id=PL123")
        #expect(f("https://youtube.com/user/someone") == "https://www.youtube.com/feeds/videos.xml?user=someone")
        #expect(f("https://www.youtube.com/@somechannel") == nil)
        #expect(FeedLinks.isYouTubeChannelPage(URL(string: "https://www.youtube.com/@somechannel")!))
        #expect(f("https://www.reddit.com/r/swift/") == "https://www.reddit.com/r/swift/.rss")
        #expect(f("https://old.reddit.com/u/spez") == "https://www.reddit.com/user/spez/.rss")
        #expect(f("https://mastodon.social/@Gargron") == "https://mastodon.social/@Gargron.rss")
        #expect(f("https://hachyderm.io/@someone") == "https://hachyderm.io/@someone.rss")
        #expect(f("https://bsky.app/profile/someone.bsky.social") == "https://bsky.app/profile/someone.bsky.social/rss")
        #expect(f("https://medium.com/@writer") == nil)
        #expect(f("https://example.com/blog") == nil)
    }

    @Test func readsTheChannelIDFromThePage() {
        let html = #"<html><meta itemprop="identifier" content="UC1234567890abcdefghijkl"></html>"#
        #expect(FeedLinks.youTubeChannelID(fromHTML: html) == "UC1234567890abcdefghijkl")
        #expect(FeedLinks.youTubeChannelID(fromHTML: #"{"externalId":"UCzzzzzzzzzzzzzzzzzzzzzz"}"#) == "UCzzzzzzzzzzzzzzzzzzzzzz")
        #expect(FeedLinks.youTubeChannelID(fromHTML: "<html></html>") == nil)
    }
}
