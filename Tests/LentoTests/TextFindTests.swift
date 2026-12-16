// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct TextFindTests {
    @Test func ignoresCaseAndAccents() {
        #expect(TextFind.count(of: "cafe", in: "Café, CAFE and café au lait") == 3)
        #expect(TextFind.count(of: "  rate ", in: "Rates rise; the rate held.") == 2)
        #expect(TextFind.count(of: "", in: "anything") == 0)
        #expect(TextFind.count(of: "aa", in: "aaaa") == 2)
    }

    @Test func attributedRangesLineUp() {
        var a = AttributedString("Read the ")
        var link = AttributedString("Café story"); link.link = URL(string: "https://example.com")
        a.append(link); a.append(AttributedString(" — café again."))
        let r = TextFind.ranges(of: "cafe", in: a)
        #expect(r.count == 2)
        #expect(String(a[r[0]].characters) == "Café")
        #expect(String(a[r[1]].characters) == "café")
    }
}

@Suite struct FuzzyFindTests {
    @Test func typosSwapsAndPrefixes() {
        #expect(TextFind.count(of: "lighthose", in: "The lighthouse keeper", fuzzy: true) == 1)     // a letter missing
        #expect(TextFind.count(of: "ligthhouse", in: "The lighthouse keeper", fuzzy: true) == 1)    // two letters swapped
        #expect(TextFind.count(of: "lightho", in: "Lighthouses of Maine", fuzzy: true) == 1)        // the start of a word
        #expect(TextFind.count(of: "montreal", in: "Coffee in Montréal.", fuzzy: true) == 1)        // accents
        #expect(TextFind.count(of: "cat", in: "The car and the cot", fuzzy: true) == 0)              // short words: exact only
        #expect(TextFind.count(of: "garden", in: "The warden walked", fuzzy: true) == 1)            // one typo, 6 letters
        #expect(TextFind.count(of: "gardening", in: "The warden walked", fuzzy: true) == 0)
    }

    @Test func wordsInOrder() {
        let text = "Russia and Ukraine begin the largest prisoner exchange."
        let r = TextFind.ranges(of: "prisner exchang", in: text, fuzzy: true)
        #expect(r.count == 1)
        #expect(String(text[r[0]]) == "prisoner exchange")
        #expect(TextFind.count(of: "exchange prisoner", in: text, fuzzy: true) == 0)
    }
}
