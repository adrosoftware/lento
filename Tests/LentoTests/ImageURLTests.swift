// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct ImageURLTests {
    let post = URL(string: "https://adro.rocks/blog/2020-12-20/la-poca-noche")
    let site = URL(string: "https://adro.rocks/")
    let feed = URL(string: "https://adro.rocks/feed.xml")

    func r(_ s: String, _ bases: [URL?]? = nil) -> String? { ImageURL.resolve(s, bases: bases ?? [post, site, feed]) }

    @Test func rootRelative() {
        #expect(r("/assets/media/the-black-bookshelf.png") == "https://adro.rocks/assets/media/the-black-bookshelf.png")
    }

    @Test func pathRelative() {
        #expect(r("img/a.jpg") == "https://adro.rocks/blog/2020-12-20/img/a.jpg")
        #expect(r("../a.jpg") == "https://adro.rocks/blog/a.jpg")
        #expect(ImageURL.rootRetry("img/a.jpg", bases: [post]) == "https://adro.rocks/img/a.jpg")
        #expect(ImageURL.rootRetry("../../a.jpg", bases: [post]) == nil, "already resolves to the root, nothing new to try")
        #expect(ImageURL.rootRetry("../media/a.jpg", bases: [post]) == "https://adro.rocks/media/a.jpg")
        #expect(ImageURL.rootRetry("/assets/a.jpg", bases: [post]) == nil, "root-relative needs no retry")
    }

    @Test func protocolRelativeAndHTTPUpgrade() {
        #expect(r("//cdn.example.com/a.jpg") == "https://cdn.example.com/a.jpg")
        #expect(r("http://images.example.com/a.jpg") == "https://images.example.com/a.jpg")
    }

    @Test func fallsBackToSiteThenFeedURL() {
        #expect(r("/a.png", [nil, site, feed]) == "https://adro.rocks/a.png")
        #expect(r("/a.png", [nil, nil, feed]) == "https://adro.rocks/a.png")
        #expect(r("a.png", [nil, nil, nil]) == nil, "nothing to resolve against")
    }

    @Test func spacesAreEncoded() {
        #expect(r("/assets/media/my photo.jpg") == "https://adro.rocks/assets/media/my%20photo.jpg")
        #expect(r("/a%20b.jpg") == "https://adro.rocks/a%20b.jpg", "no double encoding")
    }

    @Test func srcsetPicksTheBest() {
        #expect(ImageURL.best(srcset: "a-320.jpg 320w, a-1024.jpg 1024w, a-640.jpg 640w") == "a-1024.jpg")
        #expect(ImageURL.best(srcset: "a.jpg 1x, a@2x.jpg 2x") == "a@2x.jpg")
        #expect(ImageURL.best(srcset: "https://img.example/a.jpg?w=300,h=200 300w, https://img.example/b.jpg 900w") == "https://img.example/b.jpg")
    }

    @Test func lazyLoadAttributesWin() {
        let b = HTML.blocks(#"<img src="data:image/gif;base64,R0lGOD" data-src="/real.jpg">"#, baseURL: post)
        #expect(b == [.image(url: "https://adro.rocks/real.jpg", alt: "", fallback: nil)])
        let c = HTML.blocks(#"<img src="/placeholder.gif" data-lazy-src="/lazy.jpg">"#, baseURL: post)
        #expect(c == [.image(url: "https://adro.rocks/lazy.jpg", alt: "", fallback: nil)])
        let d = HTML.blocks(#"<img data-srcset="/s.jpg 400w, /l.jpg 1200w">"#, baseURL: post)
        #expect(d == [.image(url: "https://adro.rocks/l.jpg", alt: "", fallback: nil)])
    }

    @Test func pictureSourceIsUsedWhenImgHasNone() {
        let b = HTML.blocks(#"<picture><source srcset="/p-800.webp 800w, /p-1600.webp 1600w"><img alt="P"></picture>"#, baseURL: post)
        #expect(b == [.image(url: "https://adro.rocks/p-1600.webp", alt: "P", fallback: nil)])
    }

    @Test func pathRelativeBlockCarriesFallback() {
        let b = HTML.blocks(#"<img src="img/a.jpg">"#, baseURL: post)
        #expect(b == [.image(url: "https://adro.rocks/blog/2020-12-20/img/a.jpg", alt: "", fallback: "https://adro.rocks/img/a.jpg")])
    }

    @Test func thumbnailUsesFeedBasesWhenItemHasNoLink() {
        let item = ParsedItem(guid: "1", title: "", url: nil, content: #"<p><img src="/assets/media/x.png"></p>"#)
        #expect(item.thumbnailURL(fallbackBases: [site, feed]) == "https://adro.rocks/assets/media/x.png")
        let media = ParsedItem(guid: "2", title: "", url: "https://ravenshelf.com/works/a", content: "", imageURL: "/covers/a.jpg")
        #expect(media.thumbnailURL == "https://ravenshelf.com/covers/a.jpg")
    }

    /// Lazy-loading themes keep the real picture in <noscript> when the <img> has only a placeholder.
    @Test func noscriptPictureIsUsedWhenTheImgHasOnlyAPlaceholder() {
        let b = HTML.blocks(#"<p>Before</p><img src="data:image/gif;base64,R0lGOD" class="lazy"><noscript><img src="/real.jpg" alt="Real"></noscript><p>After</p>"#, baseURL: post)
        #expect(b == [.paragraph("Before"), .image(url: "https://adro.rocks/real.jpg", alt: "Real", fallback: nil), .paragraph("After")])
    }

    @Test func noscriptCopyOfAKeptPictureIsNotRepeated() {
        let b = HTML.blocks(#"<img data-src="/real.jpg"><noscript><img src="/real.jpg"></noscript><noscript>Turn on JavaScript</noscript>"#, baseURL: post)
        #expect(b == [.image(url: "https://adro.rocks/real.jpg", alt: "", fallback: nil)])
    }

    @Test func ampPictures() {
        let b = HTML.blocks(#"<amp-img src="https://cdn.example/a.jpg" width="1200" height="800" alt="A"></amp-img>"#, baseURL: post)
        #expect(b == [.image(url: "https://cdn.example/a.jpg", alt: "A", fallback: nil)])
    }

    @Test func fullPagesKeepNoscriptPictures() {
        let words = String(repeating: "Plenty of words in a paragraph about the subject at hand. ", count: 8)
        let page = #"<html><body><article><p>\#(words)</p><img src="data:image/gif;base64,R0lGOD"><noscript><img src="https://adro.rocks/photo.jpg"></noscript><p>\#(words)</p></article></body></html>"#
        let r = Readable.extract(page)
        let b = HTML.blocks(r.html, baseURL: post)
        #expect(b.contains(.image(url: "https://adro.rocks/photo.jpg", alt: "", fallback: nil)))
    }
}
