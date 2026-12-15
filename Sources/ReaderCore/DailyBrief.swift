// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// "Today so far": a short brief of the day's articles that AI keeps up to date as new ones
/// arrive. Each update sends only the articles that came in since the last one, with the brief as
/// it stands, never the whole day again.
public enum DailyBrief {
    /// One story or theme of the day, with the articles it comes from.
    public struct Theme: Codable, Hashable, Sendable {
        public var title: String
        public var text: String
        public var articleIDs: [Int64]
        public init(title: String, text: String, articleIDs: [Int64]) {
            self.title = title; self.text = text; self.articleIDs = articleIDs
        }
    }

    /// What one update added ("Since 2:10 PM").
    public struct Update: Codable, Hashable, Sendable {
        public var at: Date
        /// When the articles it covers start (the previous update).
        public var since: Date
        public var lines: [Theme]
        public init(at: Date, since: Date, lines: [Theme]) { self.at = at; self.since = since; self.lines = lines }
    }

    public struct Brief: Codable, Hashable, Sendable {
        /// The local day, "2026-12-15".
        public var day: String
        public var headline: String
        public var themes: [Theme]
        /// Newest first.
        public var updates: [Update]
        public var updatedAt: Date
        /// Articles received up to here are in the brief.
        public var coveredUntil: Date
        /// Every article sent so far, so none is sent twice.
        public var seen: [Int64]
        public var model: String
        public init(day: String, headline: String = "", themes: [Theme] = [], updates: [Update] = [], updatedAt: Date,
                    coveredUntil: Date, seen: [Int64] = [], model: String = "") {
            self.day = day; self.headline = headline; self.themes = themes; self.updates = updates
            self.updatedAt = updatedAt; self.coveredUntil = coveredUntil; self.seen = seen; self.model = model
        }
        public var isEmpty: Bool { themes.isEmpty && headline.isEmpty }
        public var articleCount: Int { seen.count }
    }

    /// An article as it's sent: title, feed and the first lines.
    public struct Item: Hashable, Sendable {
        public var id: Int64
        public var title: String
        public var feed: String
        public var preview: String
        public var received: Date
        public init(id: Int64, title: String, feed: String, preview: String, received: Date) {
            self.id = id; self.title = title; self.feed = feed; self.preview = preview; self.received = received
        }
    }

    /// How often it updates by itself.
    public enum Interval: Int, Codable, CaseIterable, Sendable, Identifiable {
        case hourly = 60, twoHours = 120, fourHours = 240, manual = 0
        public var id: Int { rawValue }
        public var label: String {
            switch self {
            case .hourly: "Every hour"
            case .twoHours: "Every 2 hours"
            case .fourHours: "Every 4 hours"
            case .manual: "Only when I ask"
            }
        }
    }

    /// Most articles sent in one update, and how much of each.
    public static let maxItems = 40
    public static let previewCharacters = 240
    /// For models that read little at once (Apple's on-device model).
    public static let smallMaxItems = 12
    public static let smallPreviewCharacters = 120

    /// The local day key for a date.
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Should an update run now? Never more than once per interval, only with something new, and
    /// right away on a new day. Asking for it (`force`) skips the interval, not the "something new".
    public static func due(brief: Brief?, now: Date, interval: Interval, newCount: Int, force: Bool = false,
                           calendar: Calendar = .current) -> Bool {
        guard newCount > 0 else { return false }
        if force { return true }
        guard interval != .manual else { return false }
        guard let brief, brief.day == day(now, calendar: calendar), !brief.isEmpty else { return true }
        return now.timeIntervalSince(brief.updatedAt) >= Double(interval.rawValue) * 60
    }

    /// The articles for the next update: today's, not already in the brief, oldest dropped past the cap.
    public static func pick(_ items: [Item], brief: Brief?, now: Date, limit: Int = maxItems, calendar: Calendar = .current) -> [Item] {
        let today = day(now, calendar: calendar)
        let seen = Set(brief?.day == today ? brief?.seen ?? [] : [])
        let start = calendar.startOfDay(for: now)
        let fresh = items.filter { $0.received >= start && $0.received <= now && !seen.contains($0.id) }
            .sorted { $0.received > $1.received }
        return Array(fresh.prefix(limit))
    }

    // MARK: Prompt

    public static let system = """
        You keep a short brief of the reader's day in news, from the articles their feeds sent today. \
        Be plain and factual, like a good editor; no hype, no opinions, no emoji. Only use what the \
        articles say. Group articles that tell the same story. Reply in exactly this format and nothing else:

        HEADLINE: one sentence on the day so far
        THEME: short title | one or two sentences | article numbers, comma-separated
        NEW: one sentence on something that arrived in this update | article numbers

        For example:
        HEADLINE: Rates and a coastal storm lead the day.
        THEME: Rates | The central bank raised rates by a quarter point; markets fell. | 12, 15
        NEW: A storm reached the coast this afternoon. | 31

        Give 3 to 6 THEME lines covering the whole day, most important first (keep earlier themes that \
        still matter and fold the new articles in). Give 1 to 4 NEW lines about only the new articles. \
        Write in the language most of the articles use.
        """

    /// The request: the brief as it stands, then the new articles, each with its number (its id).
    public static func prompt(brief: Brief?, items: [Item], now: Date, previewCharacters: Int = previewCharacters) -> String {
        var out = ""
        if let brief, !brief.isEmpty {
            out += "The brief so far:\nHEADLINE: \(brief.headline)\n"
            for t in brief.themes {
                out += "THEME: \(t.title) | \(t.text) | \(t.articleIDs.map(String.init).joined(separator: ", "))\n"
            }
            out += "\nNew articles since the last update:\n"
        } else {
            out += "Today's articles so far:\n"
        }
        for it in items {
            let preview = AIClip.line(it.preview, max: previewCharacters)
            out += "[\(it.id)] \(AIClip.line(it.title, max: 200)) (\(AIClip.line(it.feed, max: 60)))"
            out += preview.isEmpty ? "\n" : ": \(preview)\n"
        }
        return out
    }

    /// Fold the answer into the brief. Article numbers that weren't sent are dropped; an answer
    /// with no themes leaves the brief as it was.
    public static func merge(_ answer: String, into old: Brief?, items: [Item], now: Date, model: String,
                             calendar: Calendar = .current) -> Brief? {
        let today = day(now, calendar: calendar)
        let base = old?.day == today ? old : nil
        let known = Set(items.map(\.id)).union(base?.seen ?? [])
        let (headline, themes, news) = parse(answer, known: known)
        guard !themes.isEmpty else { return nil }
        let since = base?.coveredUntil ?? calendar.startOfDay(for: now)
        var updates = base?.updates ?? []
        if base != nil, !news.isEmpty { updates.insert(Update(at: now, since: since, lines: news), at: 0) }
        let covered = max(items.map(\.received).max() ?? since, since)
        var seen = base?.seen ?? []
        seen.append(contentsOf: items.map(\.id).filter { !(base?.seen ?? []).contains($0) })
        return Brief(day: today, headline: headline.isEmpty ? (base?.headline ?? "") : headline, themes: Array(themes.prefix(6)),
                     updates: Array(updates.prefix(12)), updatedAt: now, coveredUntil: covered, seen: seen, model: model)
    }

    /// Read the answer. The format asked for is one line per item with `|` between parts, but small
    /// local models often write blocks instead ("**THEME 1: Title**", the text on the next line,
    /// "Articles: [3], [7]"), so both are read.
    static func parse(_ answer: String, known: Set<Int64>) -> (String, [Theme], [Theme]) {
        enum Section { case none, headline, theme, new }
        var headline = "", themes: [Theme] = [], news: [Theme] = []
        var section = Section.none
        let tag = try! NSRegularExpression(pattern: #"^(HEADLINE|THEMES?|NEW(?: LINES| ARTICLES)?|UPDATE)\b\s*\d*\s*(?:\([^)]*\))?\s*[:.\-–—]?\s*(.*)$"#,
                                           options: [.caseInsensitive])
        for raw in AIClipText.withoutThinking(answer).split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
            while let f = line.first, "#*-•>".contains(f) { line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("_"), line.hasSuffix("_") || line.hasSuffix("*") { line = String(line.dropFirst().dropLast()) }
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: "*_ "))
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            if let m = tag.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let name = ns.substring(with: m.range(at: 1)).uppercased()
                let rest = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if name.hasPrefix("HEADLINE") {
                    section = .headline
                    if !rest.isEmpty { headline = rest; section = .none }
                } else if name.hasPrefix("THEME") {
                    section = .theme
                    if rest.contains("|") {
                        let parts = rest.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                        if !parts[0].isEmpty {
                            themes.append(Theme(title: parts[0], text: parts.count > 1 ? parts[1] : "",
                                                articleIDs: parts.count > 2 ? numbers(parts[2...].joined(separator: " "), known: known) : []))
                        }
                    } else if !rest.isEmpty {
                        themes.append(Theme(title: rest, text: "", articleIDs: []))
                    }
                } else {
                    section = .new
                    if !rest.isEmpty, !rest.hasPrefix("(") { addNew(rest, &news, known: known) }
                }
                continue
            }
            switch section {
            case .headline:
                headline = line; section = .none
            case .theme:
                guard var t = themes.popLast() else { continue }
                let ids = numbers(line, known: known)
                let isList = line.lowercased().hasPrefix("article") || line.lowercased().hasPrefix("sources")
                if isList { t.articleIDs += ids.filter { !t.articleIDs.contains($0) } }
                else {
                    t.text += (t.text.isEmpty ? "" : " ") + withoutLabel(strippedRefs(line))
                    t.articleIDs += ids.filter { !t.articleIDs.contains($0) }
                }
                themes.append(t)
            case .new:
                addNew(line, &news, known: known)
            case .none:
                if headline.isEmpty, themes.isEmpty { headline = line }
            }
        }
        themes = themes.filter { !$0.title.isEmpty }.map { t in
            var t = t
            if t.text.isEmpty { t.text = "" }
            return t
        }
        return (headline, themes, news)
    }

    static func addNew(_ line: String, _ news: inout [Theme], known: Set<Int64>) {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let text = strippedRefs(parts[0])
        guard !text.isEmpty else { return }
        let ids = numbers(parts.count > 1 ? parts[1...].joined(separator: " ") : line, known: known)
        news.append(Theme(title: "", text: text, articleIDs: ids))
    }

    /// "Description: Storms hit" → "Storms hit".
    static func withoutLabel(_ s: String) -> String {
        for label in ["Description:", "Summary:", "Text:", "Sentence:", "Details:"] where s.lowercased().hasPrefix(label.lowercased()) {
            return String(s.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    /// "Storms hit [3], [7]" → "Storms hit".
    static func strippedRefs(_ s: String) -> String {
        let r = try! NSRegularExpression(pattern: #"\s*\[(?:\d+[,\s]*)+\](?:[,\s]*\[\d+\])*"#)
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " *_"))
    }

    static func numbers(_ s: String, known: Set<Int64>) -> [Int64] {
        var out: [Int64] = []
        for part in s.split(whereSeparator: { !$0.isNumber }) {
            if let n = Int64(part), known.contains(n), !out.contains(n) { out.append(n) }
        }
        return out
    }

    // MARK: As an article

    /// The brief's entry in the list: "Today so far" today, "Brief · Mon, Dec 14" after.
    public static func title(day: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        if day == Self.day(now, calendar: calendar) { return "Today so far" }
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return "Brief · \(day)" }
        let out = DateFormatter(); out.calendar = calendar; out.timeZone = calendar.timeZone
        out.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return "Brief · " + out.string(from: d)
    }

    public static func guid(day: String) -> String { "brief-" + day }

    /// The brief as an article: HTML for the reader, plain text for search and Listen, and a preview.
    /// `sources` gives each article's title and feed; links open the article in Lento.
    public static func article(_ b: Brief, sources: [Int64: (title: String, feed: String)],
                               calendar: Calendar = .current) -> (html: String, plain: String, preview: String) {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        func links(_ ids: [Int64]) -> (html: String, plain: String) {
            var seen = Set<String>(), h: [String] = [], p: [String] = []
            for id in ids {
                guard let s = sources[id], !seen.contains(s.title) else { continue }
                seen.insert(s.title)
                let name = s.title.isEmpty ? s.feed : s.title
                h.append("<a href=\"lento://article/\(id)\">\(esc(name))</a> (\(esc(s.feed)))")
                p.append("\(name) (\(s.feed))")
            }
            return (h.joined(separator: " · "), p.joined(separator: ", "))
        }
        let time = DateFormatter(); time.calendar = calendar; time.timeZone = calendar.timeZone
        time.timeStyle = .short; time.dateStyle = .none
        var html = "", plain: [String] = []
        if !b.headline.isEmpty { html += "<p><strong>\(esc(b.headline))</strong></p>\n"; plain.append(b.headline) }
        for t in b.themes {
            html += "<h2>\(esc(t.title))</h2>\n<p>\(esc(t.text))</p>\n"
            plain.append(t.title); plain.append(t.text)
            let l = links(t.articleIDs)
            if !l.html.isEmpty { html += "<p><small>From \(l.html)</small></p>\n" }
        }
        for u in b.updates {
            let head = "Since \(time.string(from: u.since))"
            html += "<h2>\(esc(head))</h2>\n<ul>\n"
            plain.append(head)
            for line in u.lines {
                let l = links(line.articleIDs)
                html += "<li>\(esc(line.text))\(l.html.isEmpty ? "" : " <small>From \(l.html)</small>")</li>\n"
                plain.append(line.text)
            }
            html += "</ul>\n"
        }
        let n = b.seen.count
        html += "<p><small>Written by \(esc(b.model.isEmpty ? "your AI" : b.model)) from \(n) article\(n == 1 ? "" : "s"), last updated \(esc(time.string(from: b.updatedAt))).</small></p>\n"
        let preview = b.headline.isEmpty ? (b.themes.first?.text ?? "") : b.headline
        return (html, plain.joined(separator: "\n\n"), preview)
    }

    /// A rough size of one full update, for Settings: characters / 4.
    public static func estimatedTokens(items: Int = maxItems) -> Int {
        (system.count + items * (previewCharacters + 90) + 6 * 220) / 4
    }
}

/// Small text helpers for prompts.
public enum AIClip {
    /// One line, at most `max` characters, cut at a word.
    public static func line(_ s: String, max: Int) -> String {
        let one = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard one.count > max else { return one }
        let cut = one.prefix(max)
        if let space = cut.lastIndex(of: " ") { return String(cut[..<space]) + "…" }
        return String(cut) + "…"
    }
}

public enum AIClipText {
    /// Local thinking models may put their reasoning in the answer: drop <think>…</think>.
    public static func withoutThinking(_ s: String) -> String {
        guard let r = try? NSRegularExpression(pattern: "(?s)<think>.*?</think>") else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
    }
}
