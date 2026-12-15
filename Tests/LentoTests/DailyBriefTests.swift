// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// "Today so far": incremental updates, how often they run, a new day, and which articles go in.
@Suite struct DailyBriefTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    let morning = Date(timeIntervalSince1970: 1_797_321_600 + 9 * 3600)   // 2026-12-15 09:00 UTC

    func item(_ id: Int64, _ title: String, at: Date) -> DailyBrief.Item {
        DailyBrief.Item(id: id, title: title, feed: "Feed \(id)", preview: "About \(title).", received: at)
    }

    @Test func firstBriefThenAnUpdateThatOnlySendsNewArticles() throws {
        let first = [item(1, "Rates rise", at: morning.addingTimeInterval(-3600)), item(2, "Rates react", at: morning.addingTimeInterval(-1800))]
        let a1 = """
            HEADLINE: Rates lead the morning.
            THEME: Rates | The central bank raised rates; markets reacted. | 1, 2, 99
            """
        let b1 = try #require(DailyBrief.merge(a1, into: nil, items: first, now: morning, model: "m", calendar: cal))
        #expect(b1.themes.first?.articleIDs == [1, 2])     // 99 was never sent
        #expect(b1.updates.isEmpty && b1.seen == [1, 2])

        let later = morning.addingTimeInterval(3 * 3600)
        let all = first + [item(3, "Storm hits coast", at: later.addingTimeInterval(-600))]
        let picked = DailyBrief.pick(all, brief: b1, now: later, calendar: cal)
        #expect(picked.map(\.id) == [3])
        let prompt = DailyBrief.prompt(brief: b1, items: picked, now: later)
        #expect(prompt.contains("STORY: Rates") && prompt.contains("[3] Storm hits coast") && !prompt.contains("[1] Rates rise"))

        let a2 = """
            <think>let me see</think>
            HEADLINE: Rates and a storm.
            **THEME:** Rates | Unchanged since morning. | 1, 2
            THEME: Storm | A storm reached the coast. | 3
            NEW: A storm hit the coast. | 3
            """
        let b2 = try #require(DailyBrief.merge(a2, into: b1, items: picked, now: later, model: "m", calendar: cal))
        #expect(b2.themes.count == 2 && b2.headline == "Rates and a storm.")
        #expect(b2.updates.count == 1 && b2.updates[0].lines[0].articleIDs == [3] && b2.updates[0].since == b1.coveredUntil)
        #expect(b2.seen == [1, 2, 3])
    }

    @Test func readsBlockAnswersFromSmallModels() throws {
        let items = [18, 66, 63, 80].map { item(Int64($0), "Story \($0)", at: morning) }
        let answer = """
            **HEADLINE**
            Poems today explore time and death.

            **THEME 1: Time and the dawn**
            *Reflections on the turn from dusk to dawn.*
            Articles: [18], [66], [99]

            ### THEME 2 — Death
            Memory and destiny [63, 80].

            **NEW LINES (2 articles)**
            - A new poem about gardens [80]
            """
        let b = try #require(DailyBrief.merge(answer, into: nil, items: items, now: morning, model: "m", calendar: cal))
        #expect(b.headline == "Poems today explore time and death.")
        #expect(b.themes.map(\.title) == ["Time and the dawn", "Death"])
        #expect(b.themes[0].text == "Reflections on the turn from dusk to dawn." && b.themes[0].articleIDs == [18, 66])
        #expect(b.themes[1].text == "Memory and destiny." && b.themes[1].articleIDs == [63, 80])
    }

    @Test func anUnreadableAnswerKeepsTheBrief() {
        #expect(DailyBrief.merge("Sorry, I can't.", into: nil, items: [item(1, "x", at: morning)], now: morning, model: "m", calendar: cal) == nil)
    }

    @Test func updatesAreCoalescedByInterval() {
        let b = DailyBrief.Brief(day: DailyBrief.day(morning, calendar: cal), headline: "h",
                                 themes: [.init(title: "t", text: "x", articleIDs: [])], updatedAt: morning, coveredUntil: morning)
        let soon = morning.addingTimeInterval(50 * 60), later = morning.addingTimeInterval(2 * 3600)
        #expect(!DailyBrief.due(brief: b, now: soon, interval: .hourly, newCount: 3, calendar: cal))
        #expect(DailyBrief.due(brief: b, now: later, interval: .twoHours, newCount: 3, calendar: cal))
        #expect(!DailyBrief.due(brief: b, now: later, interval: .twoHours, newCount: 0, calendar: cal))   // nothing new
        #expect(!DailyBrief.due(brief: b, now: later, interval: .manual, newCount: 3, calendar: cal))
        #expect(DailyBrief.due(brief: b, now: soon, interval: .manual, newCount: 3, force: true, calendar: cal))
        #expect(DailyBrief.due(brief: nil, now: soon, interval: .fourHours, newCount: 1, calendar: cal))
    }

    @Test func aNewDayStartsFresh() throws {
        let b = try #require(DailyBrief.merge("HEADLINE: h\nTHEME: t | x | 1", into: nil, items: [item(1, "x", at: morning)], now: morning, model: "m", calendar: cal))
        let tomorrow = morning.addingTimeInterval(86_400)
        #expect(DailyBrief.due(brief: b, now: tomorrow.addingTimeInterval(-8 * 3600 + 60), interval: .fourHours, newCount: 1, calendar: cal))
        let picked = DailyBrief.pick([item(1, "x", at: morning), item(2, "y", at: tomorrow)], brief: b, now: tomorrow, calendar: cal)
        #expect(picked.map(\.id) == [2])   // yesterday's article isn't today's
        let fresh = try #require(DailyBrief.merge("HEADLINE: new\nTHEME: t | y | 2", into: b, items: picked, now: tomorrow, model: "m", calendar: cal))
        #expect(fresh.day != b.day && fresh.seen == [2] && fresh.updates.isEmpty)
    }

    @Test func capsHowManyGoInAnUpdate() {
        let many = (1...100).map { item(Int64($0), "Story \($0)", at: morning.addingTimeInterval(Double(-$0) * 60)) }
        let picked = DailyBrief.pick(many, brief: nil, now: morning, calendar: cal)
        #expect(picked.count == DailyBrief.maxItems && picked.first?.id == 1)   // newest first
        #expect(DailyBrief.prompt(brief: nil, items: [item(1, String(repeating: "word ", count: 200), at: morning)], now: morning).count < 600)
    }

    @Test func scopeAndStorage() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let g = try s.addFeed(url: "https://b.example/feed", parsed: nil)
        let other = try s.createCollection(name: "Work")
        try s.setFeedCollection(g, other)
        let now = Date()
        _ = try s.upsertItems(feedID: f, items: [ParsedItem(guid: "1", title: "Home news", url: "https://a.example/1", content: "")], now: now)
        _ = try s.upsertItems(feedID: g, items: [ParsedItem(guid: "1", title: "Work news", url: "https://b.example/1", content: "")], now: now)
        let start = Calendar.current.startOfDay(for: now)
        #expect(s.briefCandidates(since: start).count == 2)
        #expect(s.briefCandidates(since: start, collections: [other]).map(\.title) == ["Work news"])
        let id = try #require(s.briefCandidates(since: start).first?.id)
        try s.setRead(id, true)
        #expect(s.briefCandidates(since: start, skipRead: true).count == 1)
        _ = try s.addMute(MuteRule(term: "Work", mode: .word))
        try s.applyMutes()
        #expect(s.briefCandidates(since: start).map(\.title) == ["Home news"])

        let b = DailyBrief.Brief(day: "2026-12-14", headline: "h", themes: [.init(title: "t", text: "x", articleIDs: [id])],
                                 updatedAt: now, coveredUntil: now, seen: [id])
        try s.saveBrief(b)
        #expect(s.brief(day: "2026-12-14") == b)
        #expect(s.briefBefore(day: "2026-12-15")?.day == "2026-12-14")
        #expect(s.briefSources([id]).count == 1)
    }

    @Test func theBriefIsItsOwnArticle() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let now = Date()
        _ = try s.upsertItems(feedID: f, items: [ParsedItem(guid: "1", title: "Storm hits coast", url: "https://a.example/1", content: "")], now: now)
        let src = try #require(s.briefCandidates(since: Calendar.current.startOfDay(for: now)).first?.id)
        let b = DailyBrief.Brief(day: DailyBrief.day(now), headline: "A stormy day.",
                                 themes: [.init(title: "Storm", text: "A storm reached the coast.", articleIDs: [src])],
                                 updates: [.init(at: now, since: now.addingTimeInterval(-3600), lines: [.init(title: "", text: "Winds picked up.", articleIDs: [src])])],
                                 updatedAt: now, coveredUntil: now, seen: [src], model: "qwen3:4b")
        let a = DailyBrief.article(b, sources: s.briefLinkSources([src]))
        #expect(a.html.contains(">Storm</a></h2>") && a.html.contains("lento://article/\(src)") && a.html.contains("Since "))
        let id = try s.writeBriefArticle(day: b.day, title: DailyBrief.title(day: b.day, now: now), html: a.html, plain: a.plain,
                                         preview: a.preview, at: now, unread: true)
        // In the lists and search, never in its own feed list, collections, AI input or the badge.
        #expect(s.articles(ArticleQuery(source: .all)).contains { $0.id == id && $0.title == "Today so far" })
        #expect(s.articles(ArticleQuery(source: .all, search: "stormy")).contains { $0.id == id })
        #expect(!s.feeds().contains { $0.url == "lento:brief" })
        #expect(!s.briefCandidates(since: Calendar.current.startOfDay(for: now)).contains { $0.id == id })
        #expect(s.isBrief(articleID: id) && !s.isBrief(articleID: src))
        let unsorted = try #require(s.collections().first?.id)
        #expect(!s.articles(ArticleQuery(source: .collection(unsorted))).contains { $0.id == id })
        // Mutes never hide it.
        _ = try s.addMute(MuteRule(term: "stormy", mode: .word)); try s.applyMutes()
        #expect(s.articles(ArticleQuery(source: .all)).contains { $0.id == id })
        // Updating replaces the text, keeps the entry; a new day renames yesterday's.
        let again = try s.writeBriefArticle(day: b.day, title: "Today so far", html: "<p>New</p>", plain: "New", preview: "New", at: now, unread: false)
        #expect(again == id && s.article(id)?.content == "<p>New</p>")
        try s.retitleBriefs(now: now.addingTimeInterval(86_400))
        #expect(s.article(id)?.title.hasPrefix("Brief · ") == true)
        // Deleting it removes the day's brief and leaves no tombstone.
        try s.saveBrief(b)
        try s.deleteBrief(day: b.day)
        #expect(s.article(id) == nil && s.brief(day: b.day) == nil)
        #expect(try s.db.scalarInt("SELECT COUNT(*) FROM tombstones") == 0)
    }
}

/// The brief as a written summary: digests of each article first, then an overview and stories.
@Suite struct BriefSummaryTests {
    @Test func digestsAreReadAndSentInPlaceOfFirstLines() {
        let answer = "[4] The council approved 25 km of bike lanes.\n[9] **A poem** about winter light,\nwritten as one long sentence.\n[77] Not sent."
        let d = DailyBrief.parseDigests(answer, known: [4, 9])
        #expect(d[4] == "The council approved 25 km of bike lanes.")
        #expect(d[9] == "A poem about winter light, written as one long sentence.")
        #expect(d[77] == nil)
        let now = Date()
        let item = DailyBrief.Item(id: 4, title: "Bike lanes", feed: "City", preview: "First line", received: now, digest: d[4])
        let p = DailyBrief.prompt(brief: nil, items: [item], now: now)
        #expect(p.contains("25 km") && !p.contains("First line"))
        let src = DailyBrief.digestPrompt([DailyBrief.Source(id: 4, title: "Bike lanes", feed: "City", text: String(repeating: "word ", count: 1000))], characters: 300)
        #expect(src.count < 400)
    }

    @Test func overviewAndStoriesInProse() throws {
        let now = Date()
        let items = [DailyBrief.Item(id: 1, title: "Rates rise", feed: "Biz", preview: "", received: now),
                     DailyBrief.Item(id: 2, title: "Stocks slip", feed: "Biz", preview: "", received: now)]
        let answer = """
        OVERVIEW: The rate rise set the tone. Markets fell [1].
        STORY: Interest rates | The bank raised rates to 4.5%. Stocks fell 1% [2]. | 1, 2
        """
        let b = try #require(DailyBrief.merge(answer, into: nil, items: items, now: now, model: "m"))
        #expect(b.overview == "The rate rise set the tone. Markets fell.")
        #expect(b.headline == "The rate rise set the tone.")
        #expect(b.themes.first?.text == "The bank raised rates to 4.5%. Stocks fell 1%.")
        let a = DailyBrief.article(b, sources: [1: ("Rates rise", "Biz"), 2: ("Stocks slip", "Biz")])
        #expect(a.html.contains("<p>The rate rise set the tone. Markets fell.</p>"))
        #expect(a.html.contains(#"<h2><a href="lento://article/1">Interest rates</a></h2>"#))
        #expect(!DailyBrief.system.contains("in news"))
        // Briefs saved before the overview still load.
        let old = #"{"day":"2026-12-14","headline":"H","themes":[],"updates":[],"updatedAt":0,"coveredUntil":0,"seen":[],"model":""}"#
        let decoded = try JSONDecoder().decode(DailyBrief.Brief.self, from: Data(old.utf8))
        #expect(decoded.overview.isEmpty && decoded.headline == "H")
    }
}

@Suite struct BriefOwnFormatTests {
    @Test func storiesUnderTheirOwnHeadings() throws {
        let now = Date()
        let items = [164, 165, 167].map { DailyBrief.Item(id: Int64($0), title: "t", feed: "f", preview: "", received: now) }
        let answer = """
        HEADLINE: Rates and a storm.
        OVERVIEW: The bank raised rates. A storm hit the coast.
        INTEREST RATES: The central bank increased its main rate by a quarter point to 4.5%. (Articles: 164, 165)
        WEATHER AND POWER OUTAGES: A winter storm triggered flooding and outages across the coast. (Articles: 167)
        NEW: All articles for today have been included in this summary.
        """
        let b = try #require(DailyBrief.merge(answer, into: nil, items: items, now: now, model: "m"))
        #expect(b.themes.map(\.title) == ["Interest rates", "Weather and power outages"])
        #expect(b.themes[0].articleIDs == [164, 165] && b.themes[0].text == "The central bank increased its main rate by a quarter point to 4.5%.")
    }
}

@Suite struct BriefFormatRetryTests {
    @Test func answersThatMissTheFormatAreAskedAgain() {
        let bullets = "HEADLINE: A rate hike.\n\nSTORY LINES:\n- A central bank rate hike triggered a drop in stocks.\n- A storm caused outages."
        #expect(!DailyBrief.readable(bullets, known: [1, 2]))
        let good = "HEADLINE: A rate hike.\nOVERVIEW: Rates rose. Stocks fell.\nSTORY: Interest rates | The bank raised rates. | 1"
        #expect(DailyBrief.readable(good, known: [1, 2]))
    }
}

@Suite struct BriefMarkdownTests {
    @Test func numberedHeadingsWithProseBelow() throws {
        let now = Date()
        let items = [DailyBrief.Item(id: 5, title: "Storm brings heavy rain to the coast", feed: "f", preview: "", received: now,
                                     digest: "A winter storm dropped rain along the coast, flooding streets."),
                     DailyBrief.Item(id: 6, title: "Swift 6.3 adds faster builds", feed: "f", preview: "", received: now)]
        let answer = """
        Here is a concise summary:

        **1. Weather Impact and Infrastructure Disruptions**
        A coastal storm brought heavy rain, flooding streets along the coast.

        **2. Technology Updates**
        Swift 6.3 introduced faster builds.
        """
        #expect(DailyBrief.readable(answer, known: [5, 6]))
        let b = try #require(DailyBrief.merge(answer, into: nil, items: items, now: now, model: "m"))
        #expect(b.themes.map(\.title) == ["Weather Impact and Infrastructure Disruptions", "Technology Updates"])
        #expect(b.themes[0].articleIDs == [5])
        #expect(b.headline == "A coastal storm brought heavy rain, flooding streets along the coast.")
    }
}
