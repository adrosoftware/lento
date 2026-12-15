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
