// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Feed items that are plain text, not HTML: blank lines split paragraphs, verse keeps its line
/// breaks, and text that is plainly Markdown is rendered as Markdown.
enum PlainText {
    static func blocks(_ text: String) -> [ContentBlock] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let markdown = looksLikeMarkdown(normalized)
        var out: [ContentBlock] = []
        let chunks = normalized.replacingOccurrences(of: "\n[ \t\u{00A0}]*\n", with: "\u{1E}", options: .regularExpression)
            .split(separator: "\u{1E}").map(String.init)
        for chunk in chunks {
            let lines = chunk.split(separator: "\n", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }
            if markdown { out += markdownBlocks(lines); continue }
            let joined = isVerse(lines) ? lines.joined(separator: "\n") : lines.joined(separator: " ")
            out.append(.paragraph(Inline(AttributedString(HTML.collapseSpaces(joined)))))
        }
        return out
    }

    /// Several short lines that don't run on: a poem or lyrics.
    static func isVerse(_ lines: [String]) -> Bool {
        guard lines.count >= 3 else { return false }
        let avg = lines.reduce(0) { $0 + $1.count } / lines.count
        return avg < 60
    }

    /// Text in <pre> that reads like a poem rather than code: words and ordinary punctuation, short
    /// lines, no code symbols or indentation.
    static func isVersePre(_ t: String) -> Bool {
        let lines = t.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 3 else { return false }
        let symbols = t.filter { "{}[]<>=;$#/\\_|`*^~@".contains($0) }.count
        let letters = t.filter(\.isLetter).count
        let indented = lines.filter { $0.hasPrefix("  ") || $0.hasPrefix("\t") }.count
        let avg = lines.reduce(0) { $0 + $1.count } / lines.count
        return letters > 40 && symbols * 100 <= letters && indented * 4 <= lines.count && avg <= 80
    }

    static func looksLikeMarkdown(_ s: String) -> Bool {
        var signals = 0
        if s.range(of: "\\*\\*[^*\\n]+\\*\\*", options: .regularExpression) != nil { signals += 1 }
        if s.range(of: "\\[[^\\]\\n]+\\]\\(https?://[^)\\s]+\\)", options: .regularExpression) != nil { signals += 2 }
        if s.range(of: "(?m)^#{1,4} \\S", options: .regularExpression) != nil { signals += 1 }
        if s.range(of: "(?m)^([-*]|\\d+\\.) \\S", options: .regularExpression) != nil { signals += 1 }
        if s.range(of: "(?m)^> \\S", options: .regularExpression) != nil { signals += 1 }
        if s.range(of: "`[^`\\n]+`", options: .regularExpression) != nil { signals += 1 }
        return signals >= 2
    }

    static func inline(_ s: String) -> Inline {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Inline((try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s))
    }

    static func markdownBlocks(_ lines: [String]) -> [ContentBlock] {
        var out: [ContentBlock] = []
        var para: [String] = []
        func flush() { if !para.isEmpty { out.append(.paragraph(inline(para.joined(separator: " ")))); para = [] } }
        for l in lines {
            if let m = l.firstMatch(of: /^(#{1,6}) +(.+)$/) {
                flush(); out.append(.heading(inline(String(m.2)), level: m.1.count))
            } else if let m = l.firstMatch(of: /^[-*+] +(.+)$/) {
                flush(); out.append(.listItem(inline(String(m.1))))
            } else if let m = l.firstMatch(of: /^(\d+)\. +(.+)$/) {
                flush(); out.append(.listItem(inline(String(m.2)), number: Int(m.1)))
            } else if let m = l.firstMatch(of: /^> ?(.*)$/) {
                flush(); out.append(.quote(inline(String(m.1))))
            } else if l.firstMatch(of: /^([-*_] ?){3,}$/) != nil {
                flush(); out.append(.rule)
            } else {
                para.append(l)
            }
        }
        flush()
        return out
    }

    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ"]
    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎"]

    /// <sup>/<sub> text as Unicode super/subscript where every character has one (footnote marks,
    /// exponents, chemical formulas); otherwise unchanged. Footnote brackets are dropped: [3] → ³.
    static func script(_ s: String, up: Bool) -> String {
        let table = up ? superscripts : subscripts
        var t = s
        if up, t.hasPrefix("["), t.hasSuffix("]") { t = String(t.dropFirst().dropLast()) }
        guard !t.isEmpty, t.allSatisfy({ table[$0] != nil }) else { return s }
        return String(t.map { table[$0]! })
    }
}

extension HTML {
    /// Collapse runs of spaces and non-breaking spaces, but keep line breaks.
    static func collapseSpaces(_ s: String) -> String {
        s.replacingOccurrences(of: "[ \\t\\u{00A0}\\u{2007}\\u{202F}]+", with: " ", options: .regularExpression)
    }
}
