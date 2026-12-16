// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// ⌘K search: titles, text, downloaded pages, authors and feed names, best matches first.
@Suite struct FullTextSearchTests {
    func library() throws -> (FeedStore, Int64) {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil, title: "Harbor Weekly")
        let now = Date()
        let items = [
            ParsedItem(guid: "1", title: "Notes from the week", url: "https://a.example/1", author: "Ana Lima",
                       content: "<p>A long piece that mentions lighthouse keepers only once, near the end.</p>", published: now.addingTimeInterval(-60)),
            ParsedItem(guid: "2", title: "The last lighthouse keeper", url: "https://a.example/2",
                       content: "<p>About a man and his light.</p>", published: now.addingTimeInterval(-7200)),
            ParsedItem(guid: "3", title: "Café culture", url: "https://a.example/3",
                       content: "<p>Coffee and the city of Montréal at dawn.</p>", published: now.addingTimeInterval(-3600)),
        ]
        _ = try s.upsertItems(feedID: f, items: items, now: now)
        return (s, f)
    }

    @Test func titleMatchesComeFirst() throws {
        let (s, _) = try library()
        let hits = s.searchArticles("lighthouse")
        #expect(hits.map(\.article.title) == ["The last lighthouse keeper", "Notes from the week"])
        // The text match comes with its words marked.
        #expect(hits[1].snippet.contains("\u{1}lighthouse\u{2}"))
        #expect(s.searchArticles("lighthouse", titleOnly: true).map(\.article.title) == ["The last lighthouse keeper"])
    }

    @Test func prefixesPhrasesAccentsAuthorsAndFeeds() throws {
        let (s, _) = try library()
        #expect(s.searchArticles("lightho").count == 2)
        #expect(s.searchArticles("\"lighthouse keeper\"").map(\.article.title) == ["The last lighthouse keeper"])
        #expect(s.searchArticles("\"keeper lighthouse\"").isEmpty)
        #expect(s.searchArticles("montreal cafe").map(\.article.title) == ["Café culture"])
        #expect(s.searchArticles("ana lima").map(\.article.title) == ["Notes from the week"])
        #expect(s.searchArticles("harbor").count == 3)
    }

    @Test func downloadedPagesAreSearched() throws {
        let (s, _) = try library()
        let id = try #require(s.searchArticles("montreal").first?.article.id)
        #expect(s.searchArticles("croissant").isEmpty)
        try s.setFullContent(id, "<p>The full page talks about croissants too.</p>")
        #expect(s.searchArticles("croissant").map(\.article.id) == [id])
    }

    @Test func missingArticlesAreFilledIn() throws {
        let (s, _) = try library()
        try s.db.execute("DELETE FROM articles_fts")
        #expect(s.searchArticles("lighthouse").isEmpty)
        #expect(s.fillSearchIndex().missing == 3)
        #expect(s.fillSearchIndex().missing == 0)
        #expect(s.searchArticles("lighthouse").count == 2)
    }

    @Test func fastOnALargeLibrary() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://b.example/feed", parsed: nil)
        let words = ["river", "garden", "engine", "market", "winter", "signal", "harvest", "orbit", "violin", "canyon"]
        let now = Date()
        let items = (0..<20_000).map { i in
            ParsedItem(guid: "\(i)", title: "Story \(i) about \(words[i % 10])",
                       content: "<p>" + (0..<60).map { words[($0 * 7 + i) % 10] }.joined(separator: " ") + " unique\(i)</p>",
                       published: now.addingTimeInterval(Double(-i)))
        }
        _ = try s.upsertItems(feedID: f, items: items, now: now)
        let t0 = Date()
        let hits = s.searchArticles("garden eng")
        let ms = Date().timeIntervalSince(t0) * 1000
        print("SEARCH 20k articles: \(hits.count) hits in \(Int(ms)) ms")
        #expect(hits.count == 30)
        #expect(ms < 500)
    }
}

extension FullTextSearchTests {
    @Test func typosFindSimilarArticles() throws {
        let (s, _) = try library()
        let hits = s.searchArticles("lighthose")
        #expect(hits.count == 2)
        #expect(hits.filter(\.similar).count == 2)
        #expect(s.searchArticles("lighthouse").filter(\.similar).isEmpty)
    }
}
