// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Testing
@testable import ReaderCore

@Suite struct SpeechScriptTests {
    @Test func readsTitleThenProseAndSkipsTheRest() {
        let blocks: [ContentBlock] = [
            .paragraph("First paragraph."),
            .image(url: "https://x.example/a.jpg", alt: "A photo"),
            .caption("Photo by someone"),
            .heading("A heading", level: 2),
            .code("let x = 1"),
            .listItem("Milk", number: 1),
            .quote("A quote."),
        ]
        let parts = SpeechScript.parts(title: "The title", blocks: blocks)
        #expect(parts.map(\.text) == ["The title", "First paragraph.", "A heading", "1. Milk", "A quote."])
        #expect(parts[0].block == nil && parts[0].after > parts[1].after)
        #expect(parts[2].before > 0)
    }

    /// The reader marks the paragraph being read by its position in the article's full block list,
    /// so skipped blocks (a lead picture, its caption) must not shift the count.
    @Test func partsPointAtTheirBlockPosition() {
        let blocks: [ContentBlock] = [
            .image(url: "https://x.example/lead.jpg", alt: ""),
            .caption("The lead picture"),
            .paragraph("First paragraph."),
            .image(url: "https://x.example/b.jpg", alt: ""),
            .paragraph("Second paragraph."),
        ]
        let parts = SpeechScript.parts(title: "The title", blocks: blocks)
        #expect(parts.map(\.block) == [nil, 2, 4])
        // The reader shows the body without the lead picture and caption, and keeps each block's
        // position in the full list: the first paragraph shown is position 2, the one read first.
        let shown = Array(blocks.enumerated()).dropFirst(2).map(\.offset)
        #expect(shown.first == parts[1].block)
    }

    @Test func cleansWhatVoicesStumbleOn() {
        #expect(SpeechScript.clean("See https://example.com/a?b=c for more[2].") == "See for more.")
        #expect(SpeechScript.clean("Salt & pepper, e.g. here") == "Salt and pepper, for example, here")
        #expect(SpeechScript.clean("A room 3 × 4 → bigger") == "A room 3 by 4 to bigger")
        #expect(SpeechScript.clean("“Quoted” words") == "Quoted words")
    }

    @Test func lineBreaksBecomeShortPauses() {
        #expect(SpeechScript.clean("Roses are red\nViolets are blue.") == "Roses are red, Violets are blue.")
        #expect(SpeechScript.clean("Line one.\nLine two") == "Line one. Line two")
    }
}
