// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// A feed that changes an item Lento already has (a writer's edit, or a feed that starts sending
/// the picture it used to leave out) updates the saved text, keeping read state and stars.
@Suite struct FeedEditTests {
    let day0 = Date(timeIntervalSince1970: 1_790_000_000)
    static let link = "https://ravenshelf.com/works/ambigua-disidencia"
    static let photo = "https://images.unsplash.com/photo-1638058393863-4ae0d0075635?w=1200&fit=max&fm=jpg&q=80"

    /// The Raven Shelf item as the feed sends it now: the cover picture first, its credit, then the poem.
    static let ravenShelfItem = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:media="http://search.yahoo.com/mrss/" xmlns:dc="http://purl.org/dc/elements/1.1/">
    <channel><title>Adro on Raven Shelf</title><link>https://ravenshelf.com/@adro</link>
    <item>
      <title>Ambigua disidencia</title>
      <link>\(link)</link>
      <guid isPermaLink="true">\(link)</guid>
      <pubDate>Sun, 22 Mar 2026 03:54:16 +0000</pubDate>
      <dc:creator>Adro</dc:creator>
      <description>Su mirada no existía en mi memoria inmediata.</description>
      <content:encoded><![CDATA[<p><img src="https://images.unsplash.com/photo-1638058393863-4ae0d0075635?w=1200&amp;fit=max&amp;fm=jpg&amp;q=80" alt="Ambigua disidencia" width="1200" height="800" /><br />
    <small>Photo by <a href="https://unsplash.com/@nomadicfitlust">Andres Molina</a> on <a href="https://unsplash.com/">Unsplash</a></small>
    </p>
    <p>By <a href="https://ravenshelf.com/@adro">Adro</a><br /><small>Poetry · 1 min read · 81 words · Spanish</small></p>
    <p>Su mirada no existía en mi memoria inmediata. Sus palabras volaban a cientos de kilómetros por hora sobre rutas desconocidas.</p>
    <hr />
    <p><small><a href="\(link)">Read on Raven Shelf</a> · <a href="https://ravenshelf.com/@adro">More by Adro</a></small></p>
    ]]></content:encoded>
      <enclosure url="https://images.unsplash.com/photo-1638058393863-4ae0d0075635?w=1200&amp;fit=max&amp;fm=jpg&amp;q=80" length="148055" type="image/jpeg" />
      <media:thumbnail url="https://images.unsplash.com/photo-1638058393863-4ae0d0075635?w=400&amp;fit=max&amp;fm=jpg&amp;q=80" />
    </item></channel></rss>
    """

    /// The same item as Lento saved it earlier: the credit line, but no picture.
    static let earlierContent = """
    <p><small>Photo by <a href="https://unsplash.com/@nomadicfitlust">Andres Molina</a> on <a href="https://unsplash.com/">Unsplash</a></small></p>
    <p>Su mirada no existía en mi memoria inmediata. Sus palabras volaban a cientos de kilómetros por hora sobre rutas desconocidas.</p>
    """

    func parsed() throws -> ParsedItem {
        try #require(FeedParser.parse(Data(Self.ravenShelfItem.utf8)).items.first)
    }

    @Test func ravenShelfItemOpensWithItsPicture() throws {
        let it = try parsed()
        let blocks = Normalize.article(HTML.blocks(it.content, baseURL: URL(string: Self.link)),
                                       title: it.title, author: it.author, fromSite: false)
        guard case .image(let url, _, _)? = blocks.first else { Issue.record("no lead picture: \(blocks.prefix(2))"); return }
        #expect(url == Self.photo)
        // The credit under it is the picture's caption, not the first line of the poem.
        guard blocks.count > 1, case .caption(let c) = blocks[1] else { Issue.record("no caption: \(blocks.prefix(3))"); return }
        #expect(c.plain == "Photo by Andres Molina on Unsplash")
        #expect(it.thumbnailURL(fallbackBases: []) != nil)
    }

    @Test func feedEditReplacesSavedText() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://ravenshelf.com/@adro/feed", parsed: nil)
        var old = try parsed()
        old.content = Self.earlierContent
        _ = try s.upsertItems(feedID: f, items: [old], now: day0)
        let id = try #require(s.articles(ArticleQuery(source: .feed(f))).first?.id)
        try s.markRead([id], now: day0)
        try s.setStarred(id, true)

        let added = try s.upsertItems(feedID: f, items: [try parsed()], now: day0.addingTimeInterval(3600))
        #expect(added == 0)
        let a = try #require(s.article(id))
        #expect(a.content.contains("<img"))
        #expect(a.read && a.starred)
        #expect(HTML.firstImage(a.content, baseURL: URL(string: Self.link)) == Self.photo)
        #expect(s.articles(ArticleQuery(source: .feed(f), search: "Raven")).map(\.id) == [id])
    }

    @Test func unchangedItemIsLeftAlone() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://ravenshelf.com/@adro/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: [try parsed()], now: day0)
        let id = try #require(s.articles(ArticleQuery(source: .feed(f))).first?.id)
        let before = try #require(s.article(id))
        _ = try s.upsertItems(feedID: f, items: [try parsed()], now: day0.addingTimeInterval(60))
        let after = try #require(s.article(id))
        #expect(after.content == before.content)
    }

    /// A feed that cuts an item to a placeholder (members-only works) keeps the saved text.
    @Test func emptyTextKeepsSavedText() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://ravenshelf.com/@adro/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: [try parsed()], now: day0)
        var empty = try parsed()
        empty.content = "Members only: sign in to Raven Shelf to read it."
        _ = try s.upsertItems(feedID: f, items: [empty], now: day0.addingTimeInterval(60))
        let id = try #require(s.articles(ArticleQuery(source: .feed(f))).first?.id)
        #expect(try #require(s.article(id)).content.contains("<img"))
    }
}
