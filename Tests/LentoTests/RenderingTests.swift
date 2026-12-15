// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct RenderingTests {
    let base = URL(string: "https://adro.rocks/blog/2020-12-20/la-poca-noche")!

    @Test func poemKeepsLineBreaks() {
        // Raven Shelf writes verse as one <p> with <br> between lines.
        let b = HTML.blocks("<p>Your stories, interpreted by the modern world.<br>Momus.<br>Letters  branded into their hands.<br></p>")
        #expect(b.count == 1)
        guard case .paragraph(let s) = b[0] else { Issue.record("not a paragraph"); return }
        #expect(s.plain == "Your stories, interpreted by the modern world.\nMomus.\nLetters branded into their hands.")
    }

    @Test func doubleBreakSplitsParagraphs() {
        // Stanzas and <br><br> "paragraphs" both become separate paragraphs (same gap on screen).
        #expect(HTML.blocks("<p>One line.<br>Two.<br><br>Next stanza.</p>") == [.paragraph("One line.\nTwo."), .paragraph("Next stanza.")])
    }

    @Test func relativeImagesAndLinksResolve() {
        let b = HTML.blocks(#"<p>See <a href="/blog/featured/2026-03-08/its-been-a-minute/">post</a>.</p><img src="/assets/media/shelf.png" alt="Shelf">"#, baseURL: base)
        #expect(b.count == 2)
        guard case .paragraph(let s) = b[0] else { Issue.record("not a paragraph"); return }
        #expect(s.plain == "See post.")
        let links = s.text.runs.compactMap(\.link).map(\.absoluteString)
        #expect(links == ["https://adro.rocks/blog/featured/2026-03-08/its-been-a-minute/"])
        #expect(b[1] == .image(url: "https://adro.rocks/assets/media/shelf.png", alt: "Shelf"))
    }

    @Test func emphasisIsKept() {
        let b = HTML.blocks("<p>A <strong>bold</strong> and <em>quiet</em> word.</p>")
        guard case .paragraph(let s) = b.first else { Issue.record("not a paragraph"); return }
        #expect(s.plain == "A bold and quiet word.")
        let intents = s.text.runs.compactMap(\.inlinePresentationIntent)
        #expect(intents.contains(.stronglyEmphasized))
        #expect(intents.contains(.emphasized))
    }

    @Test func orderedListsAreNumbered() {
        let b = HTML.blocks("<ol start='3'><li>Three</li><li>Four</li></ol><ul><li>Dot</li></ul>")
        #expect(b == [.listItem("Three", number: 3), .listItem("Four", number: 4), .listItem("Dot")])
    }

    @Test func trackingPixelsAndInlineStylesAreDropped() {
        let b = HTML.blocks(#"<p style="text-align: justify;">Text</p><img src="https://x.example/p.gif" width="1" height="1"><img src="https://pixel.wp.com/g.gif?x=1">"#)
        #expect(b == [.paragraph("Text")])
    }

    @Test func captionsAndRules() {
        let b = HTML.blocks("<figure><img src='https://x.example/a.jpg'><figcaption>Photo by Someone</figcaption></figure><hr><p>After</p>")
        #expect(b == [.image(url: "https://x.example/a.jpg", alt: ""), .caption("Photo by Someone"), .rule, .paragraph("After")])
    }
}
