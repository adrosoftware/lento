// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct NormalizeTests {
    func clean(_ html: String, title: String = "Title") -> [ContentBlock] {
        Normalize.article(HTML.blocks(html), title: title)
    }

    @Test func plainTextParagraphsAndVerse() {
        #expect(HTML.blocks("First paragraph\nwraps here.\n\nSecond.") == [.paragraph("First paragraph wraps here."), .paragraph("Second.")])
        #expect(HTML.blocks("Short line\nanother line\nthird line") == [.paragraph("Short line\nanother line\nthird line")])
    }

    @Test func markdownLookingText() {
        let b = HTML.blocks("## Notes\n\nSome **bold** and a [link](https://x.example).\n\n- one\n- two")
        #expect(b.count == 4)
        #expect(b[0] == .heading("Notes", level: 2))
        guard case .paragraph(let p) = b[1] else { Issue.record("no paragraph"); return }
        #expect(p.plain == "Some bold and a link.")
        #expect(p.text.runs.contains { $0.link?.absoluteString == "https://x.example" })
        #expect(b[3] == .listItem("two"))
    }

    @Test func emptyParagraphsAndWidgetsGo() {
        let b = clean("<p>&nbsp;</p><p>Real text here.</p><p>•</p><p>Share this:</p><p>Like this:</p><div>Loose text in a div.</div>")
        #expect(b == [.paragraph("Real text here."), .paragraph("Loose text in a div.")])
    }

    @Test func footersGo() {
        let b = clean("<p>Body text of the post.</p><p>The post <a href='x'>Hello</a> appeared first on <a href='y'>Site</a>.</p>")
        #expect(b == [.paragraph("Body text of the post.")])
        #expect(clean("<p>Body.</p><p><a href='x'>Read more »</a></p>") == [.paragraph("Body.")])
    }

    @Test func repeatedTitleGoes() {
        #expect(clean("<h1>My Post</h1><p>Body.</p>", title: "My post") == [.paragraph("Body.")])
    }

    @Test func headingsStartAtH2AndDontSkip() {
        let b = clean("<h1>A</h1><p>x</p><h4>B</h4><p>y</p><h2>C</h2>")
        #expect(b.compactMap { if case .heading(_, let l) = $0 { l } else { nil } } == [2, 3, 3])
    }

    @Test func creditBecomesCaption() {
        let b = clean("<img src='https://x.example/a.jpg'><p>Photo: Jane Doe / Reuters</p><p>Story starts here and goes on.</p>")
        #expect(b[1] == .caption("Photo: Jane Doe / Reuters"))
        let ars = clean("<img src='https://x.example/a.jpg'><p>A view of Hubble.</p><p>Credit: Vantor</p><figcaption>A view of Hubble.</figcaption><p>Text.</p>")
        #expect(ars == [.image(url: "https://x.example/a.jpg", alt: "", fallback: nil), .caption("A view of Hubble. · Credit: Vantor"), .paragraph("Text.")])
    }

    @Test func loneVideoLinkBecomesEmbed() {
        let b = clean("<p><a href='https://www.youtube.com/watch?v=abc'>https://www.youtube.com/watch?v=abc</a></p><p>See <a href='https://youtu.be/x'>this</a> video.</p>")
        #expect(b.first == .embed(url: "https://www.youtube.com/watch?v=abc"))
        if case .paragraph = b[1] {} else { Issue.record("a link inside a sentence stays text") }
    }

    @Test func emojiImagesBecomeCharacters() {
        let b = clean("<p>Nice <img class='wp-smiley' src='https://s.w.org/images/core/emoji/15/svg/1f600.svg' alt='😀'> day</p>")
        #expect(b == [.paragraph("Nice 😀 day")])
    }

    @Test func supAndSub() {
        #expect(clean("<p>E = mc<sup>2</sup> and H<sub>2</sub>O<sup>[3]</sup></p>") == [.paragraph("E = mc² and H₂O³")])
    }

    @Test func dataTablesStayTablesLayoutTablesFlatten() {
        let data = HTML.blocks("<table><tr><th>Model</th><th>Price</th></tr><tr><td>Air</td><td>$999</td></tr><tr><td>Pro</td><td>$1,599</td></tr></table>")
        #expect(data == [.table(rows: [["Model", "Price"], ["Air", "$999"], ["Pro", "$1,599"]], header: true)])
        let layout = HTML.blocks("<table><tr><td><p>One single column of prose that is just layout.</p></td></tr></table>")
        #expect(layout == [.paragraph("One single column of prose that is just layout.")])
    }
}

@Suite struct VerseAndPreviewTests {
    @Test func stanzasFromEmptyBreakParagraphs() {
        let html = "<p>Miro el cielo rosa</p><p>Lentamente de aquel sol.</p><p><br></p><p>Miro sobre los hombros</p><p>Que va cayendo</p><p><br></p><p>Cuando siento el frío,</p>"
        let b = Normalize.article(HTML.blocks(html), title: "Palabras")
        #expect(b == [.paragraph("Miro el cielo rosa\nLentamente de aquel sol."), .paragraph("Miro sobre los hombros\nQue va cayendo"), .paragraph("Cuando siento el frío,")])
    }

    @Test func versePreBecomesStanzas() {
        let b = HTML.blocks("<pre data-verse=\"true\">Desde el sueño en que te vi partir, \nRompí en mil pedazos cada imagen, \n\nCon un movimiento, me encontré\nLos restos</pre>")
        #expect(b == [.paragraph("Desde el sueño en que te vi partir,\nRompí en mil pedazos cada imagen,"), .paragraph("Con un movimiento, me encontré\nLos restos")])
        let code = HTML.blocks("<pre>func a() {\n    return b[0];\n}\nlet x = 1;</pre>")
        if case .code = code.first {} else { Issue.record("code stays code") }
    }

    @Test func proseLosesStrayGaps() {
        let long = String(repeating: "A long sentence of prose that runs on and on. ", count: 4)
        let b = Normalize.article(HTML.blocks("<p>1 \(long)</p><p><br></p><p>2 \(long)</p><p>3 \(long)</p><p>4 \(long)</p>"), title: "")
        #expect(b.count == 4)
        #expect(!b.contains(.gap))
    }

    @Test func previewSkipsCreditsBylinesAndMetadata() {
        let html = """
        <img src="https://images.unsplash.com/a.jpg"><p>Photo by Andrew Seaman on Unsplash</p>
        <p>By Zarragan</p><p>Poetry · Free Verse · 1 min read · 135 words · Spanish</p>
        <p>Miro el cielo rosa que se despoja</p><p>Lentamente de aquel sol.</p>
        """
        #expect(Normalize.preview(html).hasPrefix("Miro el cielo rosa que se despoja Lentamente"))
        #expect(Normalize.preview("<p>The post body.</p><p>The post X appeared first on Y.</p>") == "The post body.")
    }

    @Test func siteTagLinesGo() {
        let b = Normalize.article(HTML.blocks("<p>The end of the poem.</p><p><span>Filed under</span><a href='/t'>Day of the Dead</a></p><p>8 followers · 45 works</p>"), title: "X")
        #expect(b == [.paragraph("The end of the poem.")])
    }

    @Test func repeatedMetadataLineGoes() {
        let b = Normalize.article(HTML.blocks("<p>By Adro · Prose Poetry · 1 min read · 105 words · Spanish</p><p>In Alla Prima</p><p>Body of the poem here.</p>"), title: "Tus pasos", author: "Adro")
        #expect(b == [.paragraph("Body of the poem here.")])
    }

    @Test func avatarImagesLeaveTheText() {
        let b = Normalize.article(HTML.blocks("<img src='https://www.gravatar.com/avatar/abc?s=80'><p>Body.</p>"), title: "")
        #expect(b == [.paragraph("Body.")])
    }
}

@Suite struct AuthorPhotoTests {
    @Test func findsGravatarNearTop() {
        let blocks = HTML.blocks(#"<p>Poetry</p><img src="https://www.gravatar.com/avatar/abc?s=500"><p>Text</p>"#)
        #expect(Normalize.authorPhoto(blocks)?.contains("gravatar.com/avatar") == true)
        #expect(Normalize.authorPhoto(HTML.blocks("<p>No photo here.</p>")) == nil)
    }
}
