// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

@Suite struct CalendarTests {
    func cal(_ tz: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: tz)!; return c }
    func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    let en = Locale(identifier: "en_US")

    @Test func countsFollowTheReadersOwnDay() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        // 23:30 and 00:30 UTC: different days in UTC, the same evening in Mexico City (UTC-6).
        let items = ["2026-12-03T23:30:00Z", "2026-12-04T00:30:00Z", "2026-12-04T18:00:00Z"].enumerated().map { i, d in
            ParsedItem(guid: "g\(i)", title: "T\(i)", url: "https://a.example/\(i)", content: "", published: at(d))
        }
        _ = try s.upsertItems(feedID: f, items: items, now: at("2026-12-05T00:00:00Z"))
        let from = at("2026-11-01T00:00:00Z"), to = at("2027-01-01T00:00:00Z")

        let utc = cal("UTC")
        let u = s.dayCounts(.all, from: from, to: to, calendar: utc)
        #expect(u[utc.startOfDay(for: at("2026-12-03T12:00:00Z"))] == 1)
        #expect(u[utc.startOfDay(for: at("2026-12-04T12:00:00Z"))] == 2)

        let mx = cal("America/Mexico_City")
        let m = s.dayCounts(.all, from: from, to: to, calendar: mx)
        #expect(m[mx.startOfDay(for: at("2026-12-03T23:30:00Z"))] == 2)     // Dec 3 local
        #expect(m[mx.startOfDay(for: at("2026-12-04T18:00:00Z"))] == 1)     // Dec 4 local
        #expect(s.dayCounts(.feed(f + 1), from: from, to: to, calendar: mx).isEmpty)  // respects the source
    }

    @Test func aDayRangeListsOnlyThatDay() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let items = ["2026-12-03T10:00:00Z", "2026-12-04T10:00:00Z"].enumerated().map { i, d in
            ParsedItem(guid: "g\(i)", title: "T\(i)", url: "https://a.example/\(i)", content: "", published: at(d))
        }
        _ = try s.upsertItems(feedID: f, items: items, now: at("2026-12-05T00:00:00Z"))
        let utc = cal("UTC"), day = utc.startOfDay(for: at("2026-12-03T10:00:00Z"))
        let q = ArticleQuery(source: .all, range: day..<utc.date(byAdding: .day, value: 1, to: day)!)
        #expect(s.articles(q, now: at("2026-12-05T00:00:00Z"), calendar: utc).map(\.title) == ["T0"])
    }

    @Test func readsDaysTypedIntoThePalette() {
        let c = cal("UTC")
        let now = at("2026-12-14T15:00:00Z")   // a Monday
        func p(_ s: String) -> String? {
            DayParser.parse(s, now: now, calendar: c, locale: en).map {
                let f = DateFormatter(); f.calendar = c; f.timeZone = c.timeZone; f.dateFormat = "yyyy-MM-dd"; return f.string(from: $0)
            }
        }
        #expect(p("today") == "2026-12-14")
        #expect(p("yesterday") == "2026-12-13")
        #expect(p("last Friday") == "2026-12-11")
        #expect(p("monday") == "2026-12-07")           // the one before today
        #expect(p("Dec 3") == "2026-12-03")
        #expect(p("3 December") == "2026-12-03")
        #expect(p("Dec 20") == "2025-12-20")           // not yet this year: last year's
        #expect(p("2026-06-01") == "2026-06-01")
        #expect(p("feed") == nil)
        #expect(p("add feed") == nil)
    }
}
