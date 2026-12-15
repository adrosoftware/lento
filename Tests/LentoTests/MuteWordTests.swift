// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Mutes match like Smart Feed text rules: whole words by default for new mutes, the old
/// "any part of a word" for existing ones.
@Suite struct MuteWordTests {
    func store() throws -> (FeedStore, Int64) {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let titles = ["New AI model released", "Air travel is back", "What Thai cooks said", "ai lowercase story", "Crypto winter returns", "AIR quality report"]
        _ = try s.upsertItems(feedID: f, items: titles.enumerated().map {
            ParsedItem(guid: "\($0.offset)", title: $0.element, url: "https://a.example/\($0.offset)", content: "")
        })
        return (s, f)
    }

    func hidden(_ s: FeedStore, _ m: MuteRule) throws -> [String] {
        _ = try s.addMute(m)
        try s.applyMutes()
        return try s.db.query("SELECT title FROM articles WHERE muted = 1 ORDER BY title").compactMap { $0.string("title") }
    }

    @Test func wordSkipsAirAndSaid() throws {
        let (s, _) = try store()
        #expect(try hidden(s, MuteRule(term: "AI", mode: .word)) == ["New AI model released", "ai lowercase story"])
    }

    @Test func oldTextModeStillMatchesInsideWords() throws {
        let (s, _) = try store()
        // A mute made before 1.0.2 (mode defaults to text).
        #expect(try hidden(s, MuteRule(term: "ai")).count == 5)
    }

    @Test func matchCase() throws {
        let (s, _) = try store()
        #expect(try hidden(s, MuteRule(term: "AI", mode: .word, matchCase: true)) == ["New AI model released"])
    }

    @Test func commaListAndPattern() throws {
        let (s, _) = try store()
        #expect(try hidden(s, MuteRule(term: "crypto, thai", mode: .word)) == ["Crypto winter returns", "What Thai cooks said"])
        let (t, _) = try store()
        #expect(try hidden(t, MuteRule(term: "^air\\b", mode: .pattern)) == ["AIR quality report", "Air travel is back"])
    }

    @Test func beginsWithAndIs() throws {
        let (s, _) = try store()
        #expect(try hidden(s, MuteRule(term: "air", mode: .beginsWith)) == ["AIR quality report", "Air travel is back"])
        let (t, _) = try store()
        #expect(try hidden(t, MuteRule(term: "crypto winter returns", mode: .exact)) == ["Crypto winter returns"])
    }

    @Test func countMatchesWhatItWouldHide() throws {
        let (s, _) = try store()
        #expect(s.countMatching(MuteRule(term: "AI", mode: .word)) == 2)
        #expect(s.countMatching(MuteRule(term: "AI", mode: .text)) == 5)
    }

    @Test func modesSurviveTheStore() throws {
        let (s, _) = try store()
        _ = try s.addMute(MuteRule(term: "AI", mode: .word, matchCase: true))
        let m = try #require(s.mutes().first)
        #expect(m.mode == .word && m.matchCase)
    }

    @Test func inMemoryMatchAgreesWithSQL() {
        let m = MuteRule(term: "AI", mode: .word)
        #expect(m.matches(feedID: 1, title: "AI news", preview: "", author: nil, url: nil))
        #expect(!m.matches(feedID: 1, title: "Air news", preview: "", author: nil, url: nil))
    }
}
