// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

@Suite struct NotificationTests {
    @Test func groupsPerFeedAndStaysQuietAboutMutedReadAndRepeats() throws {
        let s = try FeedStore.inMemory()
        let bbc = try s.addFeed(url: "https://bbc.example/feed", parsed: nil, title: "BBC")
        let wire = try s.addFeed(url: "https://wire.example/feed", parsed: nil, title: "Wire")
        let quiet = try s.addFeed(url: "https://quiet.example/feed", parsed: nil, title: "Quiet")
        try s.setFeedNotify(bbc, true); try s.setFeedNotify(wire, true)
        let start = s.maxArticleID()
        let now = Date()
        _ = try s.upsertItems(feedID: bbc, items: [
            ParsedItem(guid: "1", title: "Storm closes every school in the north", url: "https://news.example/storm", content: "", published: now),
            ParsedItem(guid: "2", title: "Football results from the weekend", url: "https://bbc.example/2", content: "", published: now.addingTimeInterval(-60)),
            ParsedItem(guid: "3", title: "Already read this one today", url: "https://bbc.example/3", content: "", published: now.addingTimeInterval(-120)),
        ], now: now)
        _ = try s.upsertItems(feedID: wire, items: [
            ParsedItem(guid: "1", title: "Storm closes every school in the north", url: "https://news.example/storm?utm_source=x", content: "", published: now.addingTimeInterval(-30)),
        ], now: now)
        _ = try s.upsertItems(feedID: quiet, items: [ParsedItem(guid: "1", title: "Nobody asked", url: "https://quiet.example/1", content: "")], now: now)
        try s.addMute(MuteRule(term: "football")); try s.applyMutes()
        let read = s.articles(ArticleQuery(source: .all)).first { $0.title.hasPrefix("Already") }!
        try s.setRead(read.id, true)

        let groups = s.notificationBatch(afterID: start, smartFeeds: [])
        #expect(groups.count == 1)
        #expect(groups[0].kind == .feed(bbc))
        #expect(groups[0].articles.map(\.title) == ["Storm closes every school in the north"])
        #expect(groups[0].body == "Storm closes every school in the north")
        // Nothing newer than the last check: nothing to say.
        #expect(s.notificationBatch(afterID: s.maxArticleID(), smartFeeds: []).isEmpty)
    }

    @Test func smartFeedsDontRepeatFeedNotifications() throws {
        let s = try FeedStore.inMemory()
        let a = try s.addFeed(url: "https://a.example/feed", parsed: nil, title: "A")
        let b = try s.addFeed(url: "https://b.example/feed", parsed: nil, title: "B")
        try s.setFeedNotify(a, true)
        _ = try s.upsertItems(feedID: a, items: [ParsedItem(guid: "1", title: "Apple ships a thing", url: "https://a.example/1", content: "")])
        _ = try s.upsertItems(feedID: b, items: [
            ParsedItem(guid: "1", title: "Apple again, elsewhere", url: "https://b.example/1", content: ""),
            ParsedItem(guid: "2", title: "Apple, once more", url: "https://b.example/2", content: ""),
        ])
        let smart = SmartFeed(id: 7, name: "Apple", icon: "apple.logo", rule: .search("Apple"), notify: true)
        let groups = s.notificationBatch(afterID: 0, smartFeeds: [smart])
        #expect(groups.map(\.name) == ["A", "Apple"])
        #expect(groups[1].articles.count == 2)
        #expect(groups[1].body.hasPrefix("2 new articles"))
    }
}
