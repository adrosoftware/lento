// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Find in an article: where a phrase occurs, ignoring case and accents ("cafe" finds "Café").
public enum TextFind {
    public static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// The phrase's places in the text, in order, not overlapping. `fuzzy` also takes words that
    /// are a letter or two off ("lighthose" finds "lighthouse"), word by word.
    public static func ranges(of query: String, in text: String, fuzzy: Bool = false) -> [Range<String.Index>] {
        if fuzzy { return fuzzyRanges(of: query, in: text) }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !text.isEmpty else { return [] }
        var out: [Range<String.Index>] = [], from = text.startIndex
        while from < text.endIndex, let r = text.range(of: q, options: options, range: from..<text.endIndex) {
            out.append(r)
            from = r.upperBound > r.lowerBound ? r.upperBound : text.index(after: r.lowerBound)
        }
        return out
    }

    public static func count(of query: String, in text: String, fuzzy: Bool = false) -> Int {
        ranges(of: query, in: text, fuzzy: fuzzy).count
    }

    /// The same places in an attributed text (its characters line up with its plain string).
    public static func ranges(of query: String, in text: AttributedString, fuzzy: Bool = false) -> [Range<AttributedString.Index>] {
        let plain = String(text.characters)
        let found = ranges(of: query, in: plain, fuzzy: fuzzy)
        guard !found.isEmpty else { return [] }
        let chars = text.characters
        return found.map { r in
            let lo = chars.index(chars.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: r.lowerBound))
            let hi = chars.index(lo, offsetBy: plain.distance(from: r.lowerBound, to: r.upperBound))
            return lo..<hi
        }
    }

    // MARK: Fuzzy

    public static func fold(_ s: Substring) -> [Character] {
        Array(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
    }

    static func words(_ s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = [], start: String.Index?
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c.isLetter || c.isNumber { if start == nil { start = i } }
            else if let st = start { out.append(st..<i); start = nil }
            i = s.index(after: i)
        }
        if let st = start { out.append(st..<s.endIndex) }
        return out
    }

    /// How many typos a word of this length may have: none for short words.
    public static func allowance(_ n: Int) -> Int { n <= 3 ? 0 : n <= 7 ? 1 : 2 }

    /// Whether `word` is `q` give or take a few letters. The last word of the search may be the
    /// start of a longer word ("lightho" finds "lighthouse").
    public static func close(_ q: [Character], _ word: [Character], prefix: Bool) -> Bool {
        let k = allowance(q.count)
        if prefix, word.count > q.count, editDistance(q, Array(word.prefix(q.count)), max: k) <= k { return true }
        guard abs(word.count - q.count) <= k else { return false }
        return editDistance(q, word, max: k) <= k
    }

    /// Damerau-Levenshtein distance (a swap of two letters counts as one), giving up past `limit`.
    static func editDistance(_ a: [Character], _ b: [Character], max limit: Int) -> Int {
        if a == b { return 0 }
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var older = [Int](repeating: 0, count: b.count + 1)
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            var best = i
            for j in 1...b.count {
                var d = Swift.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d = Swift.min(d, older[j - 2] + 1) }
                cur[j] = d
                best = Swift.min(best, d)
            }
            if best > limit { return limit + 1 }
            (older, prev, cur) = (prev, cur, older)
        }
        return prev[b.count]
    }

    /// Runs of words that each match the search's words in turn.
    static func fuzzyRanges(of query: String, in text: String) -> [Range<String.Index>] {
        let q = words(query).map { fold(query[$0]) }
        guard !q.isEmpty, !text.isEmpty else { return [] }
        let w = words(text)
        guard w.count >= q.count else { return [] }
        let folded = w.map { fold(text[$0]) }
        var out: [Range<String.Index>] = [], i = 0
        while i + q.count <= w.count {
            var ok = true
            for k in q.indices where !close(q[k], folded[i + k], prefix: k == q.count - 1) { ok = false; break }
            if ok { out.append(w[i].lowerBound..<w[i + q.count - 1].upperBound); i += q.count } else { i += 1 }
        }
        return out
    }
}
