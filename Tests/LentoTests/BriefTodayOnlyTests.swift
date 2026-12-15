// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// The brief covers what was published today, the same articles as the Today list, not older
/// posts that only arrived today (a new subscription, a feed catching up).
@Suite struct BriefTodayOnlyTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    let noon = Date(timeIntervalSince1970: 1_797_321_600 + 12 * 3600)   // 2026-12-15 12:00 UTC

    @Test func pickSkipsOlderPostsThatArrivedToday() {
        let items = [
            DailyBrief.Item(id: 1, title: "Today's story", feed: "A", preview: "", received: noon, published: noon.addingTimeInterval(-3600)),
            DailyBrief.Item(id: 2, title: "Last week's essay", feed: "B", preview: "", received: noon, published: noon.addingTimeInterval(-6 * 86_400)),
            DailyBrief.Item(id: 3, title: "No date given", feed: "C", preview: "", received: noon.addingTimeInterval(-60)),
        ]
        #expect(DailyBrief.pick(items, brief: nil, now: noon, calendar: cal).map(\.id) == [3, 1])
    }

    @Test func aStorySentTwiceGoesInOnce() {
        let items = [
            DailyBrief.Item(id: 1, title: "Europe votes for space programme", feed: "BBC", preview: "", received: noon, published: noon.addingTimeInterval(-3600)),
            DailyBrief.Item(id: 2, title: "Europe votes for space programme", feed: "BBC", preview: "", received: noon.addingTimeInterval(-60), published: noon.addingTimeInterval(-3600)),
            DailyBrief.Item(id: 3, title: "Europe votes for space programme", feed: "NPR", preview: "", received: noon, published: noon.addingTimeInterval(-1800)),
        ]
        #expect(DailyBrief.pick(items, brief: nil, now: noon, calendar: cal).map(\.id).sorted() == [1, 3])
    }

    @Test func candidatesMatchTheTodayList() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let today = ParsedItem(guid: "t", title: "Published this morning", url: "https://a.example/t", content: "<p>Today.</p>",
                               published: max(start, now.addingTimeInterval(-60)))
        let old = ParsedItem(guid: "o", title: "Published two weeks ago", url: "https://a.example/o", content: "<p>Old.</p>",
                             published: now.addingTimeInterval(-14 * 86_400))
        _ = try s.upsertItems(feedID: f, items: [today, old], now: now)
        let brief = s.briefCandidates(since: start).map(\.title)
        let list = s.articles(ArticleQuery(source: .all, window: .today)).map(\.title)
        #expect(brief == ["Published this morning"])
        #expect(brief == list)
    }
}

/// The day's first brief (or a rewrite) for a model that reads little at once: in passes.
@Suite struct BriefInPassesTests {
    let now = Date(timeIntervalSince1970: 1_797_321_600 + 20 * 3600)

    @Test func storiesStandForTheirArticles() {
        let partial = DailyBrief.Brief(day: "2026-12-15", headline: "", themes: [
            .init(title: "Space", text: "Europe votes for a crew programme.", articleIDs: [3, 4]),
            .init(title: "Courts", text: "A court strikes down a law.", articleIDs: [3, 7]),
        ], updates: [], updatedAt: now, coveredUntil: now, seen: [3, 4, 7])
        let n = DailyBrief.notes(from: partial, groups: [:], now: now)
        #expect(n.items.map(\.id) == [3, 7])
        #expect(n.groups[3] == [3, 4] && n.groups[7] == [3, 7])
        #expect(n.items.first?.digest == "Europe votes for a crew programme.")

        // The brief cites story 7; its sources become articles 3 and 7, and all covered articles are seen.
        let final = DailyBrief.Brief(day: "2026-12-15", headline: "h", themes: [.init(title: "Law", text: "t", articleIDs: [7])],
                                     updates: [], updatedAt: now, coveredUntil: now, seen: [7])
        let covered = [3, 4, 7, 9].map { DailyBrief.Item(id: Int64($0), title: "a\($0)", feed: "f", preview: "", received: now) }
        let b = DailyBrief.expanded(final, groups: n.groups, covered: covered)
        #expect(b.themes[0].articleIDs == [3, 7])
        #expect(b.seen == [3, 4, 7, 9])
    }

    @Test func groupsAndRequestCount() {
        let items = (1...54).map { DailyBrief.Item(id: Int64($0), title: "a", feed: "f", preview: "", received: now) }
        #expect(DailyBrief.groups(items, size: 12).map(\.count) == [12, 12, 12, 12, 6])
        #expect(DailyBrief.passCount(54, size: 12) == 5 + 2 + 1)
        #expect(DailyBrief.passCount(10, size: 12) == 1)
        #expect(DailyBrief.passCount(54, size: 40) == 2 + 1)
    }
}
