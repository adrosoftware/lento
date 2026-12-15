// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

@Suite struct PictureTests {
    @Test func asksForBiggerCopies() {
        #expect(ImageURL.larger("https://ichef.bbci.co.uk/ace/standard/240/cpsprodpb/abcd/live/x.jpg.webp")
                == "https://ichef.bbci.co.uk/ace/standard/976/cpsprodpb/abcd/live/x.jpg.webp")
        #expect(ImageURL.larger("https://ichef.bbci.co.uk/news/240/cpsprodpb/1/x.jpg") == "https://ichef.bbci.co.uk/news/976/cpsprodpb/1/x.jpg")
        #expect(ImageURL.larger("https://ichef.bbci.co.uk/news/1024/cpsprodpb/1/x.jpg") == nil)   // already big
        #expect(ImageURL.larger("https://substackcdn.com/image/fetch/w_424,c_limit,f_auto/https%3A%2F%2Fx.png")
                == "https://substackcdn.com/image/fetch/w_1200,c_limit,f_auto/https%3A%2F%2Fx.png")
        #expect(ImageURL.larger("https://miro.medium.com/v2/resize:fit:400/1*abc.png") == "https://miro.medium.com/v2/resize:fit:1400/1*abc.png")
        #expect(ImageURL.larger("https://site.example/wp-content/uploads/2026/12/photo-300x200.jpg")
                == "https://site.example/wp-content/uploads/2026/12/photo.jpg")
        #expect(ImageURL.larger("https://i0.wp.com/site.example/a.jpg?w=300") == "https://i0.wp.com/site.example/a.jpg?w=1200")
        #expect(ImageURL.larger("https://example.com/a.jpg") == nil)
    }

    @Test func looksForAPictureOnlyOnce() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: [
            ParsedItem(guid: "1", title: "No picture", url: "https://a.example/1", content: "<p>Words</p>"),
            ParsedItem(guid: "2", title: "Has one", url: "https://a.example/2", content: "", imageURL: "https://a.example/p.jpg"),
        ])
        let ids = s.articles(ArticleQuery(source: .all)).map(\.id)
        let wanted = s.articlesWantingPicture(ids)
        #expect(wanted.map(\.url) == ["https://a.example/1"])
        try s.markPictureChecked(wanted[0].id)
        #expect(s.articlesWantingPicture(ids).isEmpty)        // never asked again, found or not
    }
}

@Suite struct LatePictureTests {
    @Test func knownArticlesTakeAPictureTheFeedAddsLater() throws {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        _ = try s.upsertItems(feedID: f, items: [ParsedItem(guid: "1", title: "Poem", url: "https://a.example/1", content: "<p>Words</p>")])
        #expect(s.articles(ArticleQuery(source: .all)).first?.imageURL == nil)
        let added = try s.upsertItems(feedID: f, items: [
            ParsedItem(guid: "1", title: "Poem", url: "https://a.example/1", content: "<p>Words</p>", imageURL: "https://a.example/p.jpg")])
        #expect(added == 0)
        #expect(s.articles(ArticleQuery(source: .all)).first?.imageURL == "https://a.example/p.jpg")
    }
}

@Suite struct SamePictureTests {
    @Test func samePictureAtOtherSizes() {
        #expect(ImageURL.same("https://ichef.bbci.co.uk/news/240/cpsprodpb/abc/live/photo-1.jpg",
                              "https://ichef.bbci.co.uk/news/976/cpsprodpb/abc/live/photo-1.jpg.webp"))
        #expect(ImageURL.same("https://ex.com/wp-content/uploads/2026/12/shot-1024x768.jpg", "https://ex.com/wp-content/uploads/2026/12/shot.jpg?w=1200"))
        #expect(ImageURL.same("https://ex.com/a/GettyImages-123-scaled.jpg", "https://ex.com/a/GettyImages-123.jpg"))
    }

    @Test func differentPicturesStayApart() {
        #expect(!ImageURL.same("https://ex.com/a/header.png", "https://ex.com/a/diagram.png"))
        #expect(!ImageURL.same("https://ex.com/a/1.jpg", "https://ex.com/b/1.jpg")) // too short a name to judge
    }
}
