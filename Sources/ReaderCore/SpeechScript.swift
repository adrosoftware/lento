// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// What Listen reads, one part per paragraph, so the voice can breathe between them and the reader
/// can show where it is. Only prose: pictures, captions, code, tables and embeds are skipped, and
/// links, footnote markers and a few symbols are turned into something a voice says well.
public enum SpeechScript {
    public struct Part: Equatable, Sendable {
        public var text: String
        /// Which block it came from, by position (nil for the title), so the reader can mark it.
        public var block: Int?
        /// Silence before and after, in seconds.
        public var before: Double
        public var after: Double
    }

    public static func parts(title: String, blocks: [ContentBlock]) -> [Part] {
        var out: [Part] = []
        let t = clean(title)
        if !t.isEmpty { out.append(Part(text: t, block: nil, before: 0, after: 0.7)) }
        for (n, b) in blocks.enumerated() {
            switch b {
            case .heading(let i, _):
                let s = clean(i.plain)
                if !s.isEmpty { out.append(Part(text: s, block: n, before: 0.35, after: 0.5)) }
            case .paragraph(let i), .quote(let i):
                let s = clean(i.plain)
                if !s.isEmpty { out.append(Part(text: s, block: n, before: 0, after: 0.35)) }
            case .listItem(let i, let number):
                let s = clean(i.plain)
                if !s.isEmpty { out.append(Part(text: number.map { "\($0). " + s } ?? s, block: n, before: 0, after: 0.25)) }
            case .code, .caption, .image, .embed, .rule, .table, .gap:
                continue
            }
        }
        return out
    }

    private static let replacements: [(String, String)] = [
        // Links and markers that sound like noise.
        (#"https?://\S+"#, ""), (#"\bwww\.\S+"#, ""),
        (#"\[\d{1,3}\]"#, ""), (#"[↩︎↩]"#, ""), (#"[¹²³⁴⁵⁶⁷⁸⁹⁰]+"#, ""),
        // Abbreviations a voice tends to stumble on.
        (#"\be\.g\.,?"#, "for example,"), (#"\bi\.e\.,?"#, "that is,"), (#"\bvs\.?(?=\s)"#, "versus"),
        // Symbols.
        (#"\s*&\s*"#, " and "), (#"\s*→\s*"#, " to "), (#"\s*←\s*"#, " from "), (#"(\d)\s*×\s*(\d)"#, "$1 by $2"),
        (#"\s*[•·|]\s*"#, ", "), (#"\s+—\s+|—"#, ", "),
        // Straight quotes and brackets read better as plain pauses.
        (#"[“”«»„"]"#, ""), (#"\s*\(\s*\)"#, ""),
    ]
    private static let compiled = replacements.compactMap { p, r in
        (try? NSRegularExpression(pattern: p)).map { ($0, r) }
    }

    public static func clean(_ s: String) -> String {
        // A line break (verse, addresses) is a short pause unless the line already ends in one.
        var out = s.replacingOccurrences(of: #"([^\s.,;:!?])[ \t]*\n"#, with: "$1,\n", options: .regularExpression)
            .replacingOccurrences(of: "\n", with: " ")
        for (re, r) in compiled {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: r)
        }
        out = out.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\s+([,.;:!?])"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #",\s*,"#, with: ",", options: .regularExpression)
        return out.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
    }
}
