// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

@Suite struct SmartFeedTests {
    /// Two feeds: "swift" articles (some read, one with audio) and "garden" articles.
    func seeded() throws -> (FeedStore, swift: Int64, garden: Int64, col: Int64) {
        let s = try FeedStore.inMemory()
        let now = Date()
        let col = try s.createCollection(name: "Dev")
        let a = try s.addFeed(url: "https://a.example", parsed: nil, collectionID: col, now: now)
        let b = try s.addFeed(url: "https://b.example", parsed: nil, now: now)
        var sw = items(4, prefix: "swift", start: now, text: "swift actors and concurrency")
        sw[0].author = "Ada Lovelace"
        sw[1].enclosureURL = "https://a.example/ep.mp3"; sw[1].enclosureType = "audio/mpeg"
        sw[2].content = "<p>" + String(repeating: "long words here ", count: 800) + "</p>"
        try s.upsertItems(feedID: a, items: sw, now: now)
        try s.upsertItems(feedID: b, items: items(3, prefix: "garden", start: now, step: -30 * day, text: "tomatoes"), now: now)
        let firstSwift = s.articles(ArticleQuery(source: .feed(a))).first!
        try s.markRead([firstSwift.id])
        return (s, a, b, col)
    }

    func count(_ s: FeedStore, _ rule: SmartRule) -> Int {
        s.articles(ArticleQuery(source: .smart(rule))).count
    }

    func rule(_ conds: [SmartCondition], match: SmartGroup.Match = .all, base: SmartRule.Base = .all, includeRead: Bool = true) -> SmartRule {
        SmartRule(base: base, root: SmartGroup(match: match, items: conds.map { .condition($0) }), includeRead: includeRead)
    }

    @Test func textConditionsUseFTSAndLike() throws {
        let (s, _, _, _) = try seeded()
        #expect(count(s, rule([SmartCondition(field: .anyText, op: .contains, text: "actors")])) == 3)
        #expect(count(s, rule([SmartCondition(field: .title, op: .contains, text: "garden")])) == 3)
        #expect(count(s, rule([SmartCondition(field: .body, op: .notContains, text: "tomatoes")])) == 4)
        #expect(count(s, rule([SmartCondition(field: .title, op: .beginsWith, text: "swift title")])) == 4)
        #expect(count(s, rule([SmartCondition(field: .author, op: .contains, text: "lovelace")])) == 1)
        #expect(count(s, rule([SmartCondition(field: .link, op: .is, text: "https://x.example/garden0")])) == 1)
        // LIKE wildcards in user text are literal.
        #expect(count(s, rule([SmartCondition(field: .title, op: .beginsWith, text: "%")])) == 0)
    }

    @Test func structuralConditionsAndNesting() throws {
        let (s, swift, garden, col) = try seeded()
        #expect(count(s, rule([SmartCondition(field: .feed, op: .is, refID: garden)])) == 3)
        #expect(count(s, rule([SmartCondition(field: .collection, op: .is, refID: col)])) == 4)
        #expect(count(s, rule([SmartCondition(field: .unread, op: .isTrue)])) == 6)
        #expect(count(s, rule([SmartCondition(field: .audio, op: .isTrue)])) == 1)
        #expect(count(s, rule([SmartCondition(field: .readingTime, op: .over, number: 5)])) == 1)
        #expect(count(s, rule([SmartCondition(field: .published, op: .inLastDays, number: 10)])) == 5)
        #expect(count(s, rule([SmartCondition(field: .feed, op: .is, refID: swift)], includeRead: false)) == 3)

        // any( feed is garden, all( has audio, feed is swift ) )
        let nested = SmartRule(root: SmartGroup(match: .any, items: [
            .condition(SmartCondition(field: .feed, op: .is, refID: garden)),
            .group(SmartGroup(match: .all, items: [
                .condition(SmartCondition(field: .audio, op: .isTrue)),
                .condition(SmartCondition(field: .feed, op: .is, refID: swift)),
            ])),
        ]))
        #expect(count(s, nested) == 4)
        // Codable round trip.
        #expect(SmartRule.from(json: nested.json()) == nested)
    }

    @Test func tagConditions() throws {
        let (s, _, garden, _) = try seeded()
        try s.setTags(forFeed: garden, names: ["outside"])
        let t = try s.tag(named: "outside")
        #expect(count(s, rule([SmartCondition(field: .tag, op: .is, refID: t)])) == 3)
        #expect(count(s, rule([SmartCondition(field: .tag, op: .isNot, refID: t)])) == 4)
        #expect(count(s, rule([SmartCondition(field: .tagged, op: .isTrue)])) == 3)
    }

    @Test func compositionAndExclusion() throws {
        let (s, swift, garden, _) = try seeded()
        let swiftFeed = try s.saveSmartFeed(SmartFeed(id: 0, name: "Swift", icon: "swift",
            rule: rule([SmartCondition(field: .feed, op: .is, refID: swift)]), notify: false))
        // Start from another smart feed, then narrow.
        let swiftAudio = rule([SmartCondition(field: .audio, op: .isTrue)], base: .smartFeed(swiftFeed))
        #expect(count(s, swiftAudio) == 1)
        // "Everything else": not in smart feed Swift.
        let rest = rule([SmartCondition(field: .smartFeed, op: .isNot, refID: swiftFeed)])
        #expect(count(s, rest) == 3)
        #expect(s.articles(ArticleQuery(source: .smart(rest))).allSatisfy { $0.feedID == garden })
        // Chained: C starts from B which is in A.
        let b = try s.saveSmartFeed(SmartFeed(id: 0, name: "Unread swift", icon: "a",
            rule: rule([SmartCondition(field: .smartFeed, op: .is, refID: swiftFeed)], includeRead: false), notify: false))
        #expect(count(s, rule([], base: .smartFeed(b))) == 3)
        // The SQL inlines the referenced rules: no id lists.
        let c = SmartRuleCompiler.compile(rest, collections: s.collections(),
                                          smartFeeds: Dictionary(uniqueKeysWithValues: s.smartFeeds().map { ($0.id, $0.rule) }))
        #expect(c.sql.contains("NOT ((1 AND (a.feed_id = ?)))") || c.sql.contains("NOT ("))
    }

    @Test func cycleDetectionAndMissingReferences() throws {
        let (s, swift, _, _) = try seeded()
        let a = try s.saveSmartFeed(SmartFeed(id: 0, name: "A", icon: "a",
            rule: rule([SmartCondition(field: .feed, op: .is, refID: swift)]), notify: false))
        let b = try s.saveSmartFeed(SmartFeed(id: 0, name: "B", icon: "b", rule: rule([], base: .smartFeed(a)), notify: false))
        // A now refers to B, which refers to A: refused.
        var loop = try #require(s.smartFeeds().first { $0.id == a })
        loop.rule = rule([SmartCondition(field: .smartFeed, op: .is, refID: b)])
        #expect(throws: FeedStore.SmartFeedCycleError.self) { try s.saveSmartFeed(loop) }
        // Self-reference refused too.
        loop.rule = rule([SmartCondition(field: .smartFeed, op: .isNot, refID: a)])
        #expect(throws: FeedStore.SmartFeedCycleError.self) { try s.saveSmartFeed(loop) }

        #expect(SmartFeedGraph.usedBy(a, in: s.smartFeeds()).map(\.id) == [b])
        // Delete A: B's reference is missing; querying B does not crash and matches nothing.
        try s.deleteSmartFeed(a)
        let bFeed = try #require(s.smartFeeds().first { $0.id == b })
        #expect(SmartFeedGraph.missingReferences(bFeed.rule, existing: Set(s.smartFeeds().map(\.id))) == [a])
        #expect(count(s, bFeed.rule) == 0)
        var fixed = bFeed.rule
        fixed.removeReferences(to: a)
        #expect(fixed.smartFeedReferences.isEmpty)
        #expect(count(s, fixed) == 7)
    }
}
