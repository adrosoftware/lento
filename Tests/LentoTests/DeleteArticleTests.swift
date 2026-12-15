// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Deleted articles never come back on refresh, and can be restored for 30 days.
@Suite struct DeleteArticleTests {
    let day0 = Date(timeIntervalSince1970: 1_790_000_000)

    func item(_ guid: String, url: String, title: String = "A long enough headline here") -> ParsedItem {
        ParsedItem(guid: guid, title: title, url: url, content: "<p>Words about it.</p>", published: day0)
    }

    func setup() throws -> (FeedStore, Int64, Int64) {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: [item("1", url: "https://a.example/post-1"), item("2", url: "https://a.example/post-2", title: "Something else entirely today")], now: day0)
        let id = try #require(s.articles(ArticleQuery(source: .feed(f))).first(where: { $0.title.hasPrefix("A long") })?.id)
        return (s, f, id)
    }

    func titles(_ s: FeedStore, _ f: Int64) -> [String] { s.articles(ArticleQuery(source: .feed(f))).map(\.title) }

    @Test func sameIdDoesNotComeBack() throws {
        let (s, f, id) = try setup()
        try s.deleteArticles([id], now: day0)
        #expect(titles(s, f) == ["Something else entirely today"])
        let added = try s.upsertItems(feedID: f, items: [item("1", url: "https://a.example/post-1")], now: day0)
        #expect(added == 0 && titles(s, f).count == 1)
    }

    @Test func newIdSameLinkDoesNotComeBack() throws {
        let (s, f, id) = try setup()
        try s.deleteArticles([id], now: day0)
        #expect(try s.upsertItems(feedID: f, items: [item("1-renamed", url: "https://a.example/post-1/")], now: day0) == 0)
    }

    @Test func trackingParametersDoNotBringItBack() throws {
        let (s, f, id) = try setup()
        try s.deleteArticles([id], now: day0)
        #expect(try s.upsertItems(feedID: f, items: [item("x", url: "https://www.a.example/post-1?utm_source=rss&fbclid=abc")], now: day0) == 0)
    }

    @Test func newIdAndLinkSameHeadlineAndDayDoesNotComeBack() throws {
        let (s, f, id) = try setup()
        try s.deleteArticles([id], now: day0)
        #expect(try s.upsertItems(feedID: f, items: [item("y", url: "https://a.example/moved")], now: day0) == 0)
        // A different story still arrives.
        #expect(try s.upsertItems(feedID: f, items: [item("z", url: "https://a.example/new", title: "A brand new story arrives today")], now: day0) == 1)
    }

    @Test func restorePutsItBackAsItWas() throws {
        let (s, f, id) = try setup()
        try s.setStarred(id, true)
        try s.deleteArticles([id], now: day0)
        let gone = s.recentlyDeleted(now: day0)
        #expect(gone.map(\.title) == ["A long enough headline here"])
        let back = try s.restoreDeleted(gone.map { ($0.feedID, $0.guid) })
        #expect(back.count == 1)
        let a = try #require(s.article(back[0]))
        #expect(a.starred && a.url == "https://a.example/post-1" && a.date == day0)
        #expect(s.recentlyDeleted(now: day0).isEmpty)
        // Searchable again.
        #expect(s.articles(ArticleQuery(source: .all, search: "headline")).count == 1)
        _ = f
    }

    @Test func pruning() throws {
        let (s, f, id) = try setup()
        try s.deleteArticles([id], now: day0)
        // Still listed by the feed 60 days later: the tombstone stays, the copy is gone after 30 days.
        let later = day0.addingTimeInterval(60 * 86_400)
        _ = try s.upsertItems(feedID: f, items: [item("1", url: "https://a.example/post-1")], now: later)
        try s.pruneDeleted(now: later)
        #expect(s.recentlyDeleted(now: later).isEmpty)
        #expect(try s.upsertItems(feedID: f, items: [item("1", url: "https://a.example/post-1")], now: later) == 0)
        // Not listed for 90 more days: forgotten.
        try s.pruneDeleted(now: later.addingTimeInterval(91 * 86_400))
        #expect(try s.db.scalarInt("SELECT COUNT(*) FROM tombstones WHERE by_reader = 1") == 0)
    }
}
