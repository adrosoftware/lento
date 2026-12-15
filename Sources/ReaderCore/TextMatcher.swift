// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Text tests for Smart Feed rules beyond plain "contains": whole words, regular expressions,
/// and matching case. The database calls the same code through the `lento_match` SQL function,
/// so a preview and the saved feed always agree.
public enum TextMatcher {
    /// What a condition's text means.
    public enum Mode: String, Sendable {
        /// Whole words or phrases; commas separate alternatives ("AI, machine learning").
        case word = "w"
        /// A regular expression.
        case pattern = "r"
        /// Plain text anywhere (used to add "match case" to the old "contains").
        case text = "s"
    }

    /// The alternatives of a word condition: split at commas, quotes dropped, blank ones skipped.
    /// Each alternative is a word or a phrase of several words.
    public static func terms(_ raw: String) -> [[String]] {
        raw.split(separator: ",").compactMap { part -> [String]? in
            let words = part.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return words.isEmpty ? nil : words
        }
    }

    /// An FTS5 query for a word condition: each alternative a phrase without prefix matching, so
    /// "AI" finds "AI" and "AI-powered" but not "Air", "said" or "Thai". Nil when there are no words.
    public static func ftsWords(_ raw: String) -> String? {
        let alts = terms(raw)
        guard !alts.isEmpty else { return nil }
        return alts.map { "\"" + $0.joined(separator: " ") + "\"" }.joined(separator: " OR ")
    }

    /// Why a pattern can't be used, in plain words, or nil when it's fine.
    public static func patternError(_ pattern: String) -> String? {
        guard !pattern.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        do { _ = try NSRegularExpression(pattern: pattern); return nil } catch {
            return "This pattern isn't valid. Check its brackets, parentheses and backslashes."
        }
    }

    public static func matches(_ text: String, _ spec: String, mode: Mode, matchCase: Bool) -> Bool {
        let spec = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spec.isEmpty else { return true }
        switch mode {
        case .text:
            return text.range(of: spec, options: matchCase ? [] : [.caseInsensitive, .diacriticInsensitive]) != nil
        case .word, .pattern:
            guard let re = regex(spec, mode: mode, matchCase: matchCase) else { return false }
            return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    /// The SQL function's body: `lento_match(text, spec, flags)`, flags being a mode letter and
    /// `c` to match case.
    public static func sql(_ text: String?, _ spec: String, _ flags: String) -> Bool {
        let mode = Mode(rawValue: String(flags.prefix(1))) ?? .word
        return matches(text ?? "", spec, mode: mode, matchCase: flags.contains("c"))
    }

    static func flags(_ mode: Mode, _ matchCase: Bool) -> String { mode.rawValue + (matchCase ? "c" : "") }

    // MARK: Compiled expressions, cached

    nonisolated(unsafe) private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func regex(_ spec: String, mode: Mode, matchCase: Bool) -> NSRegularExpression? {
        let key = flags(mode, matchCase) + "\u{1}" + spec
        lock.lock(); defer { lock.unlock() }
        if let re = cache[key] { return re }
        let source: String
        switch mode {
        case .pattern: source = spec
        case .word, .text:
            let alts = terms(spec)
            guard !alts.isEmpty else { return nil }
            // A word must not touch another letter or digit; the words of a phrase may be
            // separated by anything that isn't one ("machine-learning", "machine learning").
            let edge = "[\\p{L}\\p{N}]"
            source = alts.map { words in
                "(?<!\(edge))" + words.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "[^\\p{L}\\p{N}]+") + "(?!\(edge))"
            }.joined(separator: "|")
        }
        guard let re = try? NSRegularExpression(pattern: source, options: matchCase ? [] : [.caseInsensitive]) else { return nil }
        if cache.count > 300 { cache.removeAll() }
        cache[key] = re
        return re
    }
}
