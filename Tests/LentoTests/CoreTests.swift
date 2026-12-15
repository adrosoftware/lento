// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite struct FeedParsingTests {
    @Test func rss() throws {
        let f = try FeedParser.parse(fixture("rss.xml"))
        #expect(f.title == "Example & Co")
        #expect(f.siteURL == "https://example.com/")
        #expect(f.description == "Notes on things")
        #expect(f.iconURL == "https://example.com/icon.png")
        #expect(f.items.count == 2)
        let first = f.items[0]
        #expect(first.guid == "id-1")
        #expect(first.author == "Ada")
        #expect(first.content.contains("Hello <b>world</b>"))
        #expect(first.published == ISO8601DateFormatter().date(from: "2026-12-10T09:30:00Z"))
        #expect(f.items[1].guid == "https://example.com/second")
        #expect(HTML.plainText(f.items[1].content) == "Escaped & html")
    }

    @Test func atom() throws {
        let f = try FeedParser.parse(fixture("atom.xml"), baseURL: URL(string: "https://atom.example/feed.xml"))
        #expect(f.title == "Atom Site")
        #expect(f.siteURL == "https://atom.example/")
        #expect(f.iconURL == "https://atom.example/favicon.png")
        #expect(f.items.count == 2)
        #expect(f.items[0].author == "Grace")
        #expect(f.items[0].url == "https://atom.example/one")
        #expect(HTML.plainText(f.items[0].content) == "HTML content")
        #expect(HTML.plainText(f.items[1].content).contains("XHTML body"))
        #expect(f.items[1].published != nil)
    }

    @Test func jsonFeed() throws {
        let f = try FeedParser.parse(fixture("feed.json"))
        #expect(f.title == "JSON Site")
        #expect(f.items.count == 2)
        #expect(f.items[0].author == "Lin")
        #expect(f.items[1].content == "Plain text")
        #expect(f.items[1].enclosureURL == "https://json.example/ep.mp3")
    }

    @Test func podcastEnclosure() throws {
        let f = try FeedParser.parse(fixture("podcast.xml"))
        #expect(f.items.first?.enclosureURL == "https://show.example/ep1.mp3")
        #expect(f.items.first?.enclosureType == "audio/mpeg")
        #expect(f.iconURL == "https://show.example/art.jpg")
    }

    @Test func legacyParserFallback() throws {
        let f = try FeedParser.parseLegacy(fixture("podcast.xml"))
        #expect(f.items.first?.enclosureURL == "https://show.example/ep1.mp3")
        #expect(f.title == "The Show")
    }

    @Test func rejectsHTML() {
        #expect(throws: (any Error).self) { try FeedParser.parse(Data("<html><body>Hi</body></html>".utf8)) }
    }

    @Test func dates() {
        let p = DateParser()
        #expect(p.parse("Tue, 10 Dec 2026 09:30:00 GMT") != nil)
        #expect(p.parse("10 Dec 2026 09:30:00 +0100") != nil)
        #expect(p.parse("2026-12-10T09:30:00.250Z") != nil)
        #expect(p.parse("2026-12-10") != nil)
        #expect(p.parse("garbage") == nil)
    }
}

@Suite struct HTMLTests {
    @Test func discovery() {
        let html = """
        <html><head>
        <link rel="alternate" type="application/rss+xml" href="/feed.xml">
        <link rel='alternate' type='application/atom+xml' href='https://x.example/atom'>
        <link rel="icon" href="/fav.png">
        </head></html>
        """
        let base = URL(string: "https://x.example/blog/")!
        let links = HTML.discoverFeedLinks(html, baseURL: base).map(\.absoluteString)
        #expect(links == ["https://x.example/feed.xml", "https://x.example/atom"])
        #expect(HTML.discoverIcon(html, baseURL: base)?.absoluteString == "https://x.example/fav.png")
    }

    @Test func blocks() {
        let b = HTML.blocks("<h2>Title</h2><p>One &amp; two</p><script>bad()</script><img src='/a.png' alt='A'><ul><li>Item</li></ul><blockquote>Q</blockquote>",
                            baseURL: URL(string: "https://x.example/"))
        #expect(b == [.heading("Title", level: 2), .paragraph("One & two"),
                      .image(url: "https://x.example/a.png", alt: "A"), .listItem("Item"), .quote("Q")])
    }

    @Test func readability() {
        let para = String(repeating: "This is a real sentence of the article body. ", count: 6)
        let page = "<html><nav><p>\(para)menu</p></nav><body><div><p>\(para)</p><p>\(para)</p><p>Short</p></div><footer><p>\(para)</p></footer></body></html>"
        let main = HTML.extractMainContent(page)
        #expect(!main.contains("menu"))
        #expect(!main.contains("Short"))
        #expect(main.components(separatedBy: "<p>").count == 3)
    }

    @Test func entitiesAndPreview() {
        #expect(HTML.decodeEntities("&#x2014;&#8212;&eacute;&unknown;") == "——é&unknown;")
        let long = String(repeating: "word ", count: 100)
        #expect(HTML.preview(long, limit: 20).hasSuffix("…"))
    }
}

@Suite struct TimeWindowTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }

    @Test func windows() {
        let now = ISO8601DateFormatter().date(from: "2026-12-10T15:00:00Z")! // Thursday
        let iso = ISO8601DateFormatter()
        #expect(TimeWindow.today.start(now: now, calendar: cal) == iso.date(from: "2026-12-10T00:00:00Z"))
        #expect(TimeWindow.week.start(now: now, calendar: cal) == iso.date(from: "2026-12-07T00:00:00Z"))
        #expect(TimeWindow.month.start(now: now, calendar: cal) == iso.date(from: "2026-12-01T00:00:00Z"))
        #expect(TimeWindow.year.start(now: now, calendar: cal) == iso.date(from: "2026-01-01T00:00:00Z"))
        #expect(TimeWindow.all.start(now: now, calendar: cal) == nil)
        #expect(TimeWindow.week.contains(iso.date(from: "2026-12-08T01:00:00Z")!, now: now, calendar: cal))
        #expect(!TimeWindow.week.contains(iso.date(from: "2026-12-06T23:00:00Z")!, now: now, calendar: cal))
    }
}

@Suite struct OPMLTests {
    @Test func roundTrip() throws {
        let nodes = try OPML.parse(fixture("subs.opml"))
        let flat = nodes.flatMap { $0.flattened() }
        #expect(flat.count == 3)
        #expect(flat[0].path == ["Tech", "Swift"])
        #expect(flat[2].path == [])
        let xml = OPML.export(nodes)
        let again = try OPML.parse(Data(xml.utf8))
        #expect(again == nodes)
    }

    @Test func importCreatesCollections() throws {
        let store = try FeedStore.inMemory()
        let added = try store.importOPML(try OPML.parse(fixture("subs.opml")))
        #expect(added.count == 3)
        let cols = store.collections()
        let tech = try #require(cols.first { $0.name == "Tech" })
        let swift = try #require(cols.first { $0.name == "Swift" })
        #expect(swift.parentID == tech.id)
        #expect(store.feeds().first { $0.title == "Loose" }?.collectionID == store.unsortedID)
        // Importing again adds nothing.
        #expect(try store.importOPML(try OPML.parse(fixture("subs.opml"))).isEmpty)
        // Export keeps the nesting.
        let exported = store.opmlTree()
        #expect(exported.contains { $0.title == "Tech" && $0.children.contains { $0.title == "Swift" } })
    }
}
