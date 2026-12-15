// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Articles stay until the reader removes them, even after they drop out of the feed.
@Suite struct KeepArticlesTests {
    func items(_ r: ClosedRange<Int>) -> [ParsedItem] {
        r.map { ParsedItem(guid: "g\($0)", title: "T\($0)", url: "https://a.example/\($0)", content: "<p>\($0)</p>",
                           published: Date(timeIntervalSince1970: 1_790_000_000 + Double($0) * 3600)) }
    }

    @Test func articlesThatLeaveTheFeedAreKept() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: items(1...20))
        _ = try s.upsertItems(feedID: f, items: items(21...40))      // the feed now only carries the newest 20
        #expect(s.articleCount() == 40)
    }

    @Test func nothingIsDeletedByDefault() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: items(1...5))
        for a in s.articles(ArticleQuery(source: .all)) {
            try s.setRead(a.id, true)
            try s.setFullContent(a.id, "<p>saved</p>", now: Date(timeIntervalSince1970: 0))
        }
        let p = RetentionPolicy()
        let later = Date().addingTimeInterval(5 * 365 * 86_400)
        #expect(try s.applyRetention(defaultDays: p.defaultDays, now: later) == 0)
        #expect(try s.clearFullText(olderThanDays: p.fullTextDays, now: later) == 0)
        #expect(s.articleCount() == 5)
        // The saved full text is still there to read offline.
        let a = s.articles(ArticleQuery(source: .all)).first!
        #expect(s.article(a.id)?.fullContent == "<p>saved</p>")
    }

    @Test func oldDefaultsMoveToForeverButChoicesStay() throws {
        let dec = JSONDecoder()
        let old = try dec.decode(RetentionPolicy.self, from: Data(#"{"defaultDays":90,"fullTextDays":30}"#.utf8))
        #expect(old.defaultDays == 0 && old.fullTextDays == 0)
        let chosen = try dec.decode(RetentionPolicy.self, from: Data(#"{"defaultDays":365,"fullTextDays":7}"#.utf8))
        #expect(chosen.defaultDays == 365 && chosen.fullTextDays == 7)
        // Once saved in the new format, a later choice of 90 days is respected.
        let again = try dec.decode(RetentionPolicy.self, from: JSONEncoder().encode({ var p = RetentionPolicy(); p.defaultDays = 90; return p }()))
        #expect(again.defaultDays == 90)
    }
}
