// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Find in an article: where a phrase occurs, ignoring case and accents ("cafe" finds "Café").
public enum TextFind {
    public static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// The phrase's places in the text, in order, not overlapping.
    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !text.isEmpty else { return [] }
        var out: [Range<String.Index>] = [], from = text.startIndex
        while from < text.endIndex, let r = text.range(of: q, options: options, range: from..<text.endIndex) {
            out.append(r)
            from = r.upperBound > r.lowerBound ? r.upperBound : text.index(after: r.lowerBound)
        }
        return out
    }

    public static func count(of query: String, in text: String) -> Int { ranges(of: query, in: text).count }

    /// The same places in an attributed text (its characters line up with its plain string).
    public static func ranges(of query: String, in text: AttributedString) -> [Range<AttributedString.Index>] {
        let plain = String(text.characters)
        let found = ranges(of: query, in: plain)
        guard !found.isEmpty else { return [] }
        let chars = text.characters
        return found.map { r in
            let lo = chars.index(chars.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: r.lowerBound))
            let hi = chars.index(lo, offsetBy: plain.distance(from: r.lowerBound, to: r.upperBound))
            return lo..<hi
        }
    }
}
