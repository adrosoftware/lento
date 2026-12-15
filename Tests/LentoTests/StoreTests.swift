// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

let day: TimeInterval = 86_400

func items(_ n: Int, prefix: String = "g", start: Date, step: TimeInterval = -day, text: String = "Body text") -> [ParsedItem] {
    (0..<n).map { i in
        ParsedItem(guid: "\(prefix)\(i)", title: "\(prefix) title \(i)", url: "https://x.example/\(prefix)\(i)",
                   content: "<p>\(text) \(i)</p>", published: start.addingTimeInterval(Double(i) * step))
    }
}

@Suite struct StoreTests {
    @Test func upsertSkipsDuplicatesAndTombstones() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let f = try s.addFeed(url: "https://x.example/feed", parsed: nil, now: now)
        #expect(try s.upsertItems(feedID: f, items: items(3, start: now), now: now) == 3)
        #expect(try s.upsertItems(feedID: f, items: items(3, start: now), now: now) == 0)
        #expect(s.articleCount() == 3)
        #expect(s.health(now: now).first?.receivedInWindow == 3)
    }

    @Test func queriesByWindowCollectionTagsAndSearch() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let col = try s.createCollection(name: "Tech")
        let sub = try s.createCollection(name: "Swift", parentID: col)
        let a = try s.addFeed(url: "https://a.example/feed", parsed: nil, collectionID: sub, now: now)
        let b = try s.addFeed(url: "https://b.example/feed", parsed: nil, now: now)
        try s.upsertItems(feedID: a, items: items(5, prefix: "a", start: now, text: "swift concurrency"), now: now)
        try s.upsertItems(feedID: b, items: items(5, prefix: "b", start: now, step: -40 * day, text: "gardening"), now: now)

        #expect(s.articles(ArticleQuery(source: .collection(col))).count == 5) // includes sub-collection
        #expect(s.articles(ArticleQuery(source: .all, window: .today)).count == 2)
        #expect(s.articles(ArticleQuery(source: .all, search: "concurr")).count == 5)
        #expect(s.articles(ArticleQuery(source: .all, search: "gardening 3")).count == 1)
        let oldest = s.articles(ArticleQuery(source: .feed(b), oldestFirst: true))
        #expect(oldest.first?.title == "b title 4")

        // Tags: feed tag + article tag, AND / OR.
        try s.setTags(forFeed: a, names: ["dev"])
        let bArticle = try #require(s.articles(ArticleQuery(source: .feed(b))).first)
        try s.setTags(forArticle: bArticle.id, names: ["dev", "later"])
        let dev = try s.tag(named: "dev"), later = try s.tag(named: "later")
        #expect(s.articles(ArticleQuery(source: .tags([dev], matchAll: true))).count == 6)
        #expect(s.articles(ArticleQuery(source: .tags([dev, later], matchAll: true))).count == 1)
        #expect(s.articles(ArticleQuery(source: .tags([dev, later], matchAll: false))).count == 6)
    }

    @Test func collectionMovesRefuseCycles() throws {
        let s = try FeedStore.inMemory()
        let a = try s.createCollection(name: "A")
        let b = try s.createCollection(name: "B", parentID: a)
        #expect(try s.moveCollection(a, under: b) == false)
        #expect(try s.moveCollection(b, under: nil) == true)
        #expect(try s.moveCollection(s.unsortedID, under: a) == false)
        let f = try s.addFeed(url: "https://x.example", parsed: nil, collectionID: a)
        try s.deleteCollection(a)
        #expect(s.feed(f)?.collectionID == s.unsortedID)
    }

    @Test func openedStatsAndUndoableRemoval() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let f = try s.addFeed(url: "https://x.example/feed", parsed: nil, now: now)
        try s.upsertItems(feedID: f, items: items(4, start: now), now: now)
        let first = try #require(s.articles(ArticleQuery(source: .feed(f))).first)
        try s.markOpened(first.id, now: now)
        try s.markOpened(first.id, now: now) // counted once
        let h = try #require(s.health(now: now).first)
        #expect(h.openedInWindow == 1)
        #expect(h.readRate == 0.25)
        try s.removeFeeds([f])
        #expect(s.feeds().isEmpty)
        #expect(s.articles(ArticleQuery(source: .all)).isEmpty)
        try s.restoreFeeds([f])
        #expect(s.feeds().count == 1)
        try s.removeFeeds([f]); try s.purgeRemoved()
        #expect(s.articleCount() == 0)
    }
}

@Suite struct RetentionTests {
    @Test func deletesOnlyOldReadUnstarredUntagged() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let f = try s.addFeed(url: "https://x.example/feed", parsed: nil, now: now)
        // 10 articles, one per 20 days back: ages 0, 20, ..., 180 days.
        try s.upsertItems(feedID: f, items: items(10, start: now, step: -20 * day), now: now)
        let all = s.articles(ArticleQuery(source: .feed(f)))
        try s.markRead(all.map(\.id), now: now)
        let old = all.filter { $0.date < now.addingTimeInterval(-90 * day) }
        #expect(old.count == 5)
        try s.setStarred(old[0].id, true)
        try s.setTags(forArticle: old[1].id, names: ["keep"])
        let unreadOld = old[2]
        try s.setRead(unreadOld.id, false)

        let deleted = try s.applyRetention(defaultDays: 90, now: now)
        #expect(deleted == 2)
        #expect(s.articleCount() == 8)
        // Deleted articles do not come back on the next refresh.
        #expect(try s.upsertItems(feedID: f, items: items(10, start: now, step: -20 * day), now: now) == 0)
    }

    @Test func perCollectionOverrideAndForever() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let keep = try s.createCollection(name: "Archive")
        try s.setCollectionRetention(keep, days: 0)
        let short = try s.createCollection(name: "News")
        try s.setCollectionRetention(short, days: 30)
        let a = try s.addFeed(url: "https://a.example", parsed: nil, collectionID: keep, now: now)
        let b = try s.addFeed(url: "https://b.example", parsed: nil, collectionID: short, now: now)
        try s.upsertItems(feedID: a, items: items(3, prefix: "a", start: now, step: -50 * day), now: now)
        try s.upsertItems(feedID: b, items: items(3, prefix: "b", start: now, step: -50 * day), now: now)
        try s.markRead(s.articles(ArticleQuery(source: .all)).map(\.id), now: now)
        #expect(try s.applyRetention(defaultDays: 365, now: now) == 2) // b's 50- and 100-day-old items
        #expect(s.articles(ArticleQuery(source: .feed(a))).count == 3)
    }
}

@Suite struct TidyRuleTests {
    let now = Date()

    func health(_ id: Int64, url: String = "", subscribedDaysAgo: Double = 200, received: Int = 0, opened: Int = 0,
                lastPostedDaysAgo: Double? = 1, failingDays: Double? = nil) -> FeedHealth {
        FeedHealth(feedID: id, title: "F\(id)", url: url.isEmpty ? "https://f\(id).example/feed" : url,
                   subscribedAt: now.addingTimeInterval(-subscribedDaysAgo * day),
                   receivedInWindow: received, openedInWindow: opened,
                   lastPostedAt: lastPostedDaysAgo.map { now.addingTimeInterval(-$0 * day) },
                   failingSince: failingDays.map { now.addingTimeInterval(-$0 * day) })
    }

    @Test func groups() {
        let feeds = [
            health(1, received: 30, opened: 0),                 // never read
            health(2, received: 100, opened: 2),                // rarely (2%)
            health(3, received: 100, opened: 10),               // healthy (10%)
            health(4, subscribedDaysAgo: 3, received: 10),      // new: grace period
            health(5, lastPostedDaysAgo: 200),                  // gone quiet
            health(6, failingDays: 8),                          // broken
            health(7, failingDays: 3),                          // failing, not yet broken
            health(8, url: "https://www.f1.example/feed/", subscribedDaysAgo: 10), // duplicate of 1
        ]
        let g = TidyRules.classify(feeds, now: now)
        #expect(g[.neverRead]?.map(\.feedID) == [1])
        #expect(g[.rarelyRead]?.map(\.feedID) == [2])
        #expect(g[.goneQuiet]?.map(\.feedID) == [5])
        #expect(g[.broken]?.map(\.feedID) == [6])
        #expect(g[.duplicates]?.map(\.feedID) == [8])
    }

    @Test func thresholdsAdjustable() {
        var t = TidyThresholds()
        t.rarelyPercent = 15
        t.brokenDays = 2
        let g = TidyRules.classify([health(3, received: 100, opened: 10), health(7, failingDays: 3)], thresholds: t, now: now)
        #expect(g[.rarelyRead]?.map(\.feedID) == [3])
        #expect(g[.broken]?.map(\.feedID) == [7])
    }

    @Test func frequencyLabels() {
        #expect(FeedStore.frequencyLabel(perWeek: 3) == "~3/week")
        #expect(FeedStore.frequencyLabel(perWeek: 21) == "~3/day")
        #expect(FeedStore.frequencyLabel(perWeek: 0.5) == "~2/month")
        #expect(FeedStore.frequencyLabel(perWeek: 0) == "No recent posts")
    }
}

@Suite struct ChangeFeedURLTests {
    @Test func keepsArticlesTagsAndCollection() throws {
        let s = try FeedStore.inMemory()
        let now = Date()
        let col = try s.createCollection(name: "Design")
        let f = try s.addFeed(url: "http://old.example/feed", parsed: nil, collectionID: col, now: now)
        try s.upsertItems(feedID: f, items: items(4, start: now), now: now)
        try s.setTags(forFeed: f, names: ["ux"])
        try s.recordFetchFailure(f, error: "404", now: now)
        #expect(try s.changeFeedURL(f, to: "https://new.example/feed.xml"))
        let feed = try #require(s.feeds().first { $0.id == f })
        #expect(feed.url == "https://new.example/feed.xml")
        #expect(feed.collectionID == col)
        #expect(feed.failingSince == nil && feed.lastError == nil)
        #expect(s.articleCount() == 4)
        #expect(s.tags(forFeed: f).map(\.name) == ["ux"])
    }

    @Test func refusesAnAddressAnotherFeedUses() throws {
        let s = try FeedStore.inMemory()
        let a = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.addFeed(url: "https://b.example/feed", parsed: nil)
        #expect(try s.changeFeedURL(a, to: "https://b.example/feed") == false)
        #expect(s.feeds().first { $0.id == a }?.url == "https://a.example/feed")
    }
}

@Suite struct BrokenFeedTests {
    @Test func brokenOnlyAfterFailuresInARow() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://slow.example/feed", parsed: nil)
        func feed() -> Feed { s.feeds().first { $0.id == f }! }
        try s.recordFetchFailure(f, error: "The request timed out.")
        #expect(feed().failCount == 1 && !feed().isBroken(after: 3))
        try s.recordFetchFailure(f, error: "The request timed out.")
        try s.recordFetchFailure(f, error: "The request timed out.")
        #expect(feed().isBroken(after: 3))
        #expect(!feed().isBroken(after: 5))
        try s.recordFetchSuccess(f, etag: nil, lastModified: nil)
        #expect(feed().failCount == 0 && !feed().isBroken(after: 1))
    }

    @Test func changingTheAddressClearsTheCount() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://old.example/feed", parsed: nil)
        for _ in 0..<4 { try s.recordFetchFailure(f, error: "HTTP 404") }
        try s.changeFeedURL(f, to: "https://new.example/feed")
        #expect(s.feeds().first { $0.id == f }?.failCount == 0)
    }

    @Test func causesGroupFailures() {
        #expect(FetchProblem(raw: "HTTP 404").cause == .gone)
        #expect(FetchProblem(raw: "A server with the specified hostname could not be found.").cause == .gone)
        #expect(FetchProblem(raw: "not a valid feed").cause == .moved)
        #expect(FetchProblem(raw: "HTTP 403").cause == .blocked)
        #expect(FetchProblem(raw: "The request timed out.").cause == .slow)
        #expect(FetchProblem(raw: "HTTP 503").cause == .slow)
        #expect(FetchProblem(raw: "HTTP 429").cause == .rateLimited)
        #expect(FetchProblem(raw: "something odd").cause == .other)
    }

    @Test func timeoutReachesTheSession() {
        #expect(FeedFetcher.makeSession(timeout: 45).configuration.timeoutIntervalForRequest == 45)
        #expect(FeedFetcher.makeSession().configuration.timeoutIntervalForRequest == FeedFetcher.defaultTimeout)
    }
}
