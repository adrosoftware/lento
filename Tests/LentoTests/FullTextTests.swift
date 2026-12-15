// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct UserAgentTests {
    @Test func feedFormat() {
        #expect(UserAgent.feed(version: "1.0.0", os: "26.3") == "Lento/1.0.0 (Macintosh; macOS 26.3; +https://adro.rocks/lento)")
        #expect(UserAgent.feed().hasPrefix("Lento/"))
        #expect(UserAgent.feed().contains("+\(UserAgent.infoURL)"))
    }

    @Test func browserFormat() {
        let ua = UserAgent.browser(version: "1.0.0")
        #expect(ua.hasPrefix("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15"))
        #expect(ua.contains("Safari/605.1.15"))
        #expect(ua.hasSuffix(" Lento/1.0.0"))
    }

    @Test func noPersonalDetails() {
        // Leave out the info URL itself (it may contain the developer's name, e.g. adro.rocks).
        let ua = (UserAgent.feed() + UserAgent.browser()).replacingOccurrences(of: UserAgent.infoURL, with: "")
        #expect(!ua.contains(NSUserName()))
        #expect(!ua.contains(Host.current().localizedName ?? "\u{0}"))
    }
}

@Suite struct FieldChoiceTests {
    let long = String(repeating: "A full sentence of the article body goes here. ", count: 40)

    @Test func rssPrefersContentEncoded() throws {
        let xml = """
        <?xml version="1.0"?><rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>T</title>
        <item><title>One</title><link>https://x.example/1</link><guid>1</guid>
        <description>Short teaser…</description><content:encoded><![CDATA[<p>\(long)</p>]]></content:encoded></item>
        </channel></rss>
        """
        let f = try FeedParser.parse(Data(xml.utf8))
        #expect(f.items[0].content.contains("A full sentence"))
    }

    @Test func rssUsesDescriptionWhenEncodedIsAStub() throws {
        let xml = """
        <?xml version="1.0"?><rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>T</title>
        <item><title>One</title><guid>1</guid><content:encoded><![CDATA[<p>Read on.</p>]]></content:encoded>
        <description><![CDATA[<p>\(long)</p>]]></description></item></channel></rss>
        """
        let f = try FeedParser.parse(Data(xml.utf8))
        #expect(f.items[0].content.contains("A full sentence"))
    }

    @Test func escapedHTMLIsDecodedOnce() throws {
        let xml = """
        <?xml version="1.0"?><rss version="2.0"><channel><title>T</title>
        <item><title>One</title><guid>1</guid><description>&lt;p&gt;Fish &amp;amp; chips&lt;/p&gt;</description></item></channel></rss>
        """
        let f = try FeedParser.parse(Data(xml.utf8))
        #expect(HTML.blocks(f.items[0].content) == [.paragraph("Fish & chips")])
    }

    @Test func atomPrefersContentOverSummary() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?><feed xmlns="http://www.w3.org/2005/Atom"><title>T</title>
        <entry><title>One</title><id>1</id><link href="https://x.example/1"/><updated>2026-01-01T00:00:00Z</updated>
        <summary>Teaser</summary><content type="html">&lt;p&gt;\(long)&lt;/p&gt;</content></entry></feed>
        """
        let f = try FeedParser.parse(Data(xml.utf8))
        #expect(f.items[0].content.contains("A full sentence"))
    }

    @Test func atomXHTMLContentKeepsMarkup() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?><feed xmlns="http://www.w3.org/2005/Atom"><title>T</title>
        <entry><title>One</title><id>1</id><updated>2026-01-01T00:00:00Z</updated>
        <content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Hello <em>there</em></p></div></content></entry></feed>
        """
        let f = try FeedParser.parse(Data(xml.utf8))
        #expect(f.items[0].content.contains("<em>there</em>"))
    }

    @Test func jsonFeedPrefersContentHTML() throws {
        let json = #"{"version":"https://jsonfeed.org/version/1.1","title":"T","items":[{"id":"1","content_html":"<p>\#(long)</p>","content_text":"plain","summary":"sum"}]}"#
        let f = try FeedParser.parse(Data(json.utf8))
        #expect(f.items[0].content.hasPrefix("<p>A full sentence"))
        let json2 = #"{"version":"https://jsonfeed.org/version/1.1","title":"T","items":[{"id":"1","content_text":"Line one\n\nLine two","summary":"sum"}]}"#
        #expect(try FeedParser.parse(Data(json2.utf8)).items[0].content.contains("Line one"))
    }
}

@Suite struct ExtractionTests {
    let para = String(repeating: "This is a real sentence of the article body with enough words. ", count: 5)

    @Test func picksArticleBodyOverRelatedPosts() {
        let page = """
        <html><body><nav><p>\(para) menu</p></nav>
        <div class="site"><article class="post"><div class="entry-content" itemprop="articleBody">
        <p>\(para)</p><p>\(para)</p><div class="share-buttons"><p>Share this on every network you know about right now please.</p></div><p>\(para) end</p>
        </div><div class="related-posts"><p>\(para) related</p></div></article></div>
        <footer><p>\(para) footer</p></footer></body></html>
        """
        let r = Readable.extract(page)
        #expect(r.html.contains("end"))
        #expect(!r.html.contains("related"))
        #expect(!r.html.contains("menu"))
        #expect(!r.html.contains("footer"))
        #expect(!r.html.contains("Share this"))
        #expect(!r.isWall)
    }

    @Test func detectsMembersWall() {
        let page = "<html><body><article><p>This story is for Club members. Become a member to read it, or sign in to continue.</p></article></body></html>"
        #expect(Readable.extract(page).isWall)
    }

    @Test func teasers() {
        #expect(Readable.looksLikeTeaser("<p>Members only: sign in to Raven Shelf to read it.</p>"))
        let long = String(repeating: "word ", count: 200)
        #expect(Readable.looksLikeTeaser("<p>\(long) Continue reading</p>"))
        #expect(Readable.looksLikeTeaser("<p>\(long)</p><p>The post Something appeared first on Nautilus.</p>"))
        #expect(!Readable.looksLikeTeaser("<p>\(long)</p><p>\(long)</p><p>The end.</p>"))
        // Ars Technica ends its excerpts like this.
        #expect(Readable.looksLikeTeaser("<p>\(long)</p><p><a href='x'>Read full article</a></p><p><a href='y'>Comments</a></p>"))
    }
}

@Suite struct ChromeTests {
    @Test func dropsPageFurnitureBeforeTheStory() {
        let blocks = HTML.blocks("""
        <p><a href="/subscribe">Subscribe to skip ads</a>Advertisement</p><p><a href="/tech">Technology</a></p>
        <h1>Inside the New Normal</h1><p>They certainly seem like an everyday occurrence now</p><p>By Someone</p>
        <img src="https://x.example/lead.jpg"><p>The scale and pace of attacks is rapidly accelerating across the world, and every week brings more.</p>
        <p>Advertisement</p><p>Second real paragraph with plenty of words to count as part of the story itself.</p>
        """)
        let t = Readable.trimChrome(blocks, title: "Inside the New Normal")
        #expect(t.first == .image(url: "https://x.example/lead.jpg", alt: "", fallback: nil))
        #expect(t.count == 3)
    }
}
