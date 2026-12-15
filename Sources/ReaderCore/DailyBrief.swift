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
        /// One sentence on the day: the entry's preview in the list.
        public var headline: String
        /// A short paragraph on the day so far, at the top of the brief.
        public var overview: String
        public var themes: [Theme]
        /// Newest first.
        public var updates: [Update]
        public var updatedAt: Date
        /// Articles received up to here are in the brief.
        public var coveredUntil: Date
        /// Every article sent so far, so none is sent twice.
        public var seen: [Int64]
        public var model: String
        public init(day: String, headline: String = "", overview: String = "", themes: [Theme] = [], updates: [Update] = [], updatedAt: Date,
                    coveredUntil: Date, seen: [Int64] = [], model: String = "") {
            self.day = day; self.headline = headline; self.overview = overview; self.themes = themes; self.updates = updates
            self.updatedAt = updatedAt; self.coveredUntil = coveredUntil; self.seen = seen; self.model = model
        }
        enum CodingKeys: String, CodingKey { case day, headline, overview, themes, updates, updatedAt, coveredUntil, seen, model }
        /// Briefs saved before the overview existed still load.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = try c.decode(String.self, forKey: .day)
            headline = try c.decodeIfPresent(String.self, forKey: .headline) ?? ""
            overview = try c.decodeIfPresent(String.self, forKey: .overview) ?? ""
            themes = try c.decodeIfPresent([Theme].self, forKey: .themes) ?? []
            updates = try c.decodeIfPresent([Update].self, forKey: .updates) ?? []
            updatedAt = try c.decode(Date.self, forKey: .updatedAt)
            coveredUntil = try c.decode(Date.self, forKey: .coveredUntil)
            seen = try c.decodeIfPresent([Int64].self, forKey: .seen) ?? []
            model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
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
        /// When the feed says it was published (the day lists go by this too). Lento's arrival
        /// time when the feed gives no date.
        public var published: Date
        /// What the article says, in a few sentences, written from its first paragraphs.
        public var digest: String?
        public init(id: Int64, title: String, feed: String, preview: String, received: Date, published: Date? = nil, digest: String? = nil) {
            self.id = id; self.title = title; self.feed = feed; self.preview = preview; self.received = received
            self.published = published ?? received; self.digest = digest
        }
    }

    // MARK: Digests

    /// An article's opening, sent once to write its digest.
    public struct Source: Hashable, Sendable {
        public var id: Int64
        public var title: String
        public var feed: String
        public var text: String
        public init(id: Int64, title: String, feed: String, text: String) { self.id = id; self.title = title; self.feed = feed; self.text = text }
    }

    /// How much of each article goes into its digest, and how long a digest may be in the brief's request.
    public static let digestSourceCharacters = 2_000
    public static let smallDigestSourceCharacters = 1_000
    public static let digestCharacters = 600
    public static let smallDigestCharacters = 320

    public static let digestSystem = """
        For each numbered article, write two or three plain sentences on what it actually says: the \
        main point, key facts, names or numbers, and its argument or conclusion if it has one. Only \
        what the text says; no opinions, no hype. Poems, essays and personal posts are fine: say \
        what they are about. Write in the article's language. Reply with one line per article, \
        starting with its number in brackets, and nothing else:
        [<article number>] <two or three sentences on that article>
        """

    public static func digestPrompt(_ sources: [Source], characters: Int = digestSourceCharacters) -> String {
        sources.map { s in
            let text = String(s.text.prefix(characters)).trimmingCharacters(in: .whitespacesAndNewlines)
            return "[\(s.id)] \(AIClip.line(s.title, max: 200)) (\(AIClip.line(s.feed, max: 60)))\n\(text)"
        }.joined(separator: "\n\n")
    }

    /// `[12] text` lines; numbers that weren't sent are dropped.
    public static func parseDigests(_ answer: String, known: Set<Int64>) -> [Int64: String] {
        var out: [Int64: String] = [:], current: Int64?
        let start = try! NSRegularExpression(pattern: #"^[\s*#\-]*\[?(\d+)\]?[*:.)\-–—\s]+(.*)$"#)
        for raw in AIClipText.withoutThinking(answer).split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            if let m = start.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
               let id = Int64(ns.substring(with: m.range(at: 1))) {
                // A number that wasn't sent starts a line that's dropped.
                current = known.contains(id) ? id : nil
                guard let id = current else { continue }
                let text = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { out[id] = text }
            } else if let id = current {
                // A digest that runs onto the next line.
                out[id] = ((out[id] ?? "") + " " + line).trimmingCharacters(in: .whitespaces)
            }
        }
        return out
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
        // Published today, like the Today list: an older post that only arrived today (a new
        // subscription, a feed catching up) isn't today's news.
        let fresh = items.filter { $0.published >= start && $0.published <= now && !seen.contains($0.id) }
            .sorted { $0.published > $1.published }
            // A feed that sends the same story again under a new id: once is enough.
            .reduce(into: (seen: Set<String>(), out: [Item]())) { acc, it in
                let key = it.feed + "\u{1}" + it.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if it.title.isEmpty || acc.seen.insert(key).inserted { acc.out.append(it) }
            }.out
        return Array(fresh.prefix(limit))
    }

    // MARK: Prompt

    public static let system = """
        You write a short summary of what the reader's feeds brought today: blogs, essays, poetry, \
        design, tech, news, whatever they follow. Write like a good editor: plain, specific and \
        neutral; no hype, no opinions, no emoji. Use only what the article digests say, never add \
        facts; when articles disagree, say so. Group articles about the same subject. Reply in exactly \
        this format and nothing else:

        HEADLINE: one sentence on the day so far
        OVERVIEW: three to five sentences on what the day has been about overall
        STORY: a few words naming its subject | two to four sentences: what happened or what the \
        articles say, with key facts and numbers, and why it matters when the articles say so (no \
        commentary of your own) | article numbers, comma-separated
        NEW: one or two sentences on what this update adds | article numbers

        The shape, with placeholders in angle brackets (write about the articles, never about these):
        HEADLINE: <the day so far in one sentence>
        OVERVIEW: <three to five sentences>
        STORY: <subject> | <what the articles say about it> | <article numbers, e.g. 12, 15>
        NEW: <what the new articles add> | <article numbers>

        Name each story by its subject, from what the articles are about; never a label like "News", \
        "Top news" or "Updates". Give 3 to 6 STORY lines covering the whole day, most important first \
        (keep earlier stories that still matter, rewritten with what's new). Give 1 to 3 NEW lines \
        about only the new articles. Write in the language most of the articles use.
        """

    /// A digest's room in the brief's request: less for models that read little.
    static func digestCharacters(for previewCharacters: Int) -> Int {
        previewCharacters < Self.previewCharacters ? smallDigestCharacters : digestCharacters
    }

    /// The request: the brief as it stands, then the new articles, each with its number (its id).
    public static func prompt(brief: Brief?, items: [Item], now: Date, previewCharacters: Int = previewCharacters) -> String {
        var out = ""
        if let brief, !brief.isEmpty {
            out += "The brief so far:\nHEADLINE: \(brief.headline)\n"
            if !brief.overview.isEmpty { out += "OVERVIEW: \(brief.overview)\n" }
            for t in brief.themes {
                out += "STORY: \(t.title) | \(t.text) | \(t.articleIDs.map(String.init).joined(separator: ", "))\n"
            }
            out += "\nNew articles since the last update:\n"
        } else {
            out += "Today's articles so far:\n"
        }
        for it in items {
            let about = it.digest.map { AIClip.line($0, max: digestCharacters(for: previewCharacters)) } ?? AIClip.line(it.preview, max: previewCharacters)
            out += "[\(it.id)] \(AIClip.line(it.title, max: 200)) (\(AIClip.line(it.feed, max: 60)))"
            out += about.isEmpty ? "\n" : ": \(about)\n"
        }
        return out
    }

    // MARK: The whole day in passes

    /// A model that reads little at once writes the day's first brief (or a rewrite) in passes:
    /// each group of articles becomes a few stories, then the brief is written from the stories.
    /// `groups` says which articles each item stands for (an article stands for itself).
    public static func notes(from partial: Brief, groups: [Int64: [Int64]], now: Date) -> (items: [Item], groups: [Int64: [Int64]]) {
        var items: [Item] = [], out: [Int64: [Int64]] = [:], used = Set<Int64>()
        for t in partial.themes {
            let covered = t.articleIDs.flatMap { groups[$0] ?? [$0] }
            // Each story goes by one of its own article numbers, so the next pass can cite it.
            guard let key = t.articleIDs.first(where: { !used.contains($0) }), !covered.isEmpty else { continue }
            used.insert(key)
            var seen = Set<Int64>()
            out[key] = covered.filter { seen.insert($0).inserted }
            items.append(Item(id: key, title: t.title, feed: out[key]!.count == 1 ? "1 article" : "\(out[key]!.count) articles",
                              preview: t.text, received: now, published: now, digest: t.text))
        }
        return (items, out)
    }

    /// The brief written from stories, its sources put back: every article each story stands for,
    /// and every article the passes covered as seen.
    public static func expanded(_ b: Brief, groups: [Int64: [Int64]], covered: [Item]) -> Brief {
        var b = b
        for i in b.themes.indices {
            var seen = Set<Int64>()
            b.themes[i].articleIDs = b.themes[i].articleIDs.flatMap { groups[$0] ?? [$0] }.filter { seen.insert($0).inserted }
        }
        b.seen = covered.map(\.id)
        b.coveredUntil = max(covered.map(\.received).max() ?? b.coveredUntil, b.coveredUntil)
        return b
    }

    /// Groups of at most `size`, in order.
    public static func groups(_ items: [Item], size: Int) -> [[Item]] {
        stride(from: 0, to: items.count, by: max(1, size)).map { Array(items[$0..<min($0 + max(1, size), items.count)]) }
    }

    /// How many requests a brief in passes takes: one per group, again for the stories while
    /// they don't fit, then the brief (a rough count for the progress, assuming four stories a group).
    public static func passCount(_ n: Int, size: Int) -> Int {
        var n = n, total = 0
        while n > size { let g = (n + size - 1) / size; total += g; n = min(g * 4, n - 1) }
        return total + 1
    }

    /// Asked again when an answer misses the format (small local models now and then).
    public static let formatReminder = """
        Your answer didn't follow the format. Reply again with the same content in exactly this format \
        and nothing else: a HEADLINE: line, an OVERVIEW: line, then STORY: subject | two to four \
        sentences | article numbers, then NEW: lines.
        """

    /// Whether an answer has what a brief needs: stories with titles, text and sources.
    public static func readable(_ answer: String, known: Set<Int64>) -> Bool {
        let (_, overview, themes, _) = parse(answer, known: known)
        return !themes.isEmpty && (!overview.isEmpty || themes.count >= 2)
    }

    /// Fold the answer into the brief. Article numbers that weren't sent are dropped; an answer
    /// with no themes leaves the brief as it was.
    public static func merge(_ answer: String, into old: Brief?, items: [Item], now: Date, model: String,
                             calendar: Calendar = .current) -> Brief? {
        let today = day(now, calendar: calendar)
        let base = old?.day == today ? old : nil
        let known = Set(items.map(\.id)).union(base?.seen ?? [])
        var (headline, overview, themes, news) = parse(answer, known: known)
        // Stories given without article numbers get the new articles they share words with.
        for i in themes.indices where themes[i].articleIDs.isEmpty {
            themes[i].articleIDs = matching(themes[i].title + " " + themes[i].text, items)
        }
        guard !themes.isEmpty else { return nil }
        let since = base?.coveredUntil ?? calendar.startOfDay(for: now)
        var updates = base?.updates ?? []
        if base != nil, !news.isEmpty { updates.insert(Update(at: now, since: since, lines: news), at: 0) }
        let covered = max(items.map(\.received).max() ?? since, since)
        var seen = base?.seen ?? []
        seen.append(contentsOf: items.map(\.id).filter { !(base?.seen ?? []).contains($0) })
        return Brief(day: today, headline: headline.isEmpty ? (base?.headline ?? "") : headline,
                     overview: overview.isEmpty ? (base?.overview ?? "") : overview, themes: Array(themes.prefix(6)),
                     updates: Array(updates.prefix(12)), updatedAt: now, coveredUntil: covered, seen: seen, model: model)
    }

    /// Read the answer. The format asked for is one line per item with `|` between parts, but small
    /// local models often write blocks instead ("**THEME 1: Title**", the text on the next line,
    /// "Articles: [3], [7]"), so both are read.
    static func parse(_ answer: String, known: Set<Int64>) -> (String, String, [Theme], [Theme]) {
        enum Section { case none, headline, overview, theme, new }
        var headline = "", overview = "", themes: [Theme] = [], news: [Theme] = []
        var section = Section.none
        let tag = try! NSRegularExpression(pattern: #"^(HEADLINE|OVERVIEW|SUMMARY|THEMES?|STOR(?:Y|IES)(?: LINES)?|NEW(?: LINES| ARTICLES)?|UPDATE)\b\s*\d*\s*(?:\([^)]*\))?\s*[:.\-–—]?\s*(.*)$"#,
                                           options: [.caseInsensitive])
        let numbered = try! NSRegularExpression(pattern: #"^(?:\d{1,2}[.)]|#{1,3})\s+([^.!?]{3,80})$"#)
        let shouted = try! NSRegularExpression(pattern: #"^([A-Z][A-Z0-9 &/,'’\-]{2,48}):\s+(.{20,})$"#)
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
                } else if name == "OVERVIEW" || name == "SUMMARY" {
                    section = .overview
                    overview = strippedRefs(rest)
                } else if name.hasPrefix("THEME") || name.hasPrefix("STOR") {
                    section = .theme
                    if rest.contains("|") {
                        let parts = rest.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                        if !parts[0].isEmpty {
                            themes.append(Theme(title: parts[0], text: parts.count > 1 ? strippedRefs(parts[1]) : "",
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
            // A numbered or marked heading on its own line ("1. Weather and outages"), its text below.
            if let m = numbered.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                themes.append(Theme(title: ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces), text: "", articleIDs: []))
                section = .theme
                continue
            }
            // A story under its own heading, as small models write them: "INTEREST RATES: text (Articles: 3, 7)".
            if let m = shouted.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let title = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let body = ns.substring(with: m.range(at: 2))
                let ids = numbers(body, known: known)
                themes.append(Theme(title: title.prefix(1).uppercased() + title.dropFirst().lowercased(),
                                    text: withoutLabel(strippedRefs(body.replacingOccurrences(of: #"\s*\((?:articles?|sources?)?:?\s*[\d,\s]+\)"#, with: "",
                                                                                                  options: [.regularExpression, .caseInsensitive]))),
                                    articleIDs: ids))
                section = .theme
                continue
            }
            switch section {
            case .headline:
                headline = line; section = .none
            case .overview:
                overview += (overview.isEmpty ? "" : " ") + strippedRefs(line)
            case .theme:
                let low = line.lowercased()
                if low.hasPrefix("(note") || low.hasPrefix("note:") { continue }   // the model's asides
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
                // Not the model's preamble ("Here is a summary:", "Based on the articles…").
                let low = line.lowercased()
                if headline.isEmpty, themes.isEmpty, !line.hasSuffix(":"), !low.hasPrefix("here"), !low.hasPrefix("based on") { headline = line }
            }
        }
        themes = themes.filter { !$0.title.isEmpty }.map { t in
            var t = t
            if t.text.isEmpty { t.text = "" }
            return t
        }
        themes = themes.filter { !$0.text.isEmpty }
        if headline.isEmpty, !overview.isEmpty { headline = firstSentence(overview) }
        if headline.isEmpty, let first = themes.first { headline = firstSentence(first.text) }
        return (headline, overview, themes, news)
    }

    /// The articles whose title (and digest) share at least two longer words with a story.
    static func matching(_ text: String, _ items: [Item]) -> [Int64] {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count > 4 }.map(String.init))
        }
        let story = words(text)
        return items.filter { words($0.title + " " + ($0.digest ?? "")).intersection(story).count >= 2 }.map(\.id)
    }

    static func firstSentence(_ s: String) -> String {
        guard let r = s.range(of: #"[.!?](\s|$)"#, options: .regularExpression) else { return s }
        return String(s[..<r.upperBound]).trimmingCharacters(in: .whitespaces)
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
    /// An article the brief was written from, for the list at its end.
    public struct SourceDetail: Sendable {
        public var id: Int64, title: String, feed: String, published: Date, received: Date
        public init(id: Int64, title: String, feed: String, published: Date, received: Date) {
            self.id = id; self.title = title; self.feed = feed; self.published = published; self.received = received
        }
    }

    public static func article(_ b: Brief, sources: [Int64: (title: String, feed: String)], details: [SourceDetail] = [],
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
        // The overview paragraph; briefs written before it existed show their headline instead.
        let intro = b.overview.isEmpty ? b.headline : b.overview
        if !intro.isEmpty { html += "<p>\(esc(intro))</p>\n"; plain.append(intro) }
        for t in b.themes {
            // The heading opens the story's main article; the sources below open each one.
            if let main = t.articleIDs.first(where: { sources[$0] != nil }) {
                html += "<h2><a href=\"lento://article/\(main)\">\(esc(t.title))</a></h2>\n"
            } else {
                html += "<h2>\(esc(t.title))</h2>\n"
            }
            html += "<p>\(esc(t.text))</p>\n"
            plain.append(t.title); plain.append(t.text)
            let l = links(t.articleIDs)
            if !l.html.isEmpty { html += "<p><small>From \(l.html)</small></p>\n" }
        }
        for u in b.updates {
            let head = "Since \(time.string(from: u.since))"
            html += "<h2>\(esc(head))</h2>\n"
            plain.append(head)
            html += "<p>\(esc(u.lines.map(\.text).joined(separator: " ")))</p>\n"
            plain.append(u.lines.map(\.text).joined(separator: " "))
            let l = links(u.lines.flatMap(\.articleIDs))
            if !l.html.isEmpty { html += "<p><small>From \(l.html)</small></p>\n" }
        }
        let n = b.seen.count
        html += "<p><small>Written by \(esc(b.model.isEmpty ? "your AI" : b.model)) from \(n) article\(n == 1 ? "" : "s"), last updated \(esc(time.string(from: b.updatedAt))).</small></p>\n"
        // Every article the brief was written from, so what went in can be checked.
        if !details.isEmpty {
            let stamp = DateFormatter(); stamp.calendar = calendar; stamp.timeZone = calendar.timeZone
            stamp.dateStyle = .medium; stamp.timeStyle = .short; stamp.doesRelativeDateFormatting = true
            html += "<h2>Sources</h2>\n<ul>\n"
            for d in details.sorted(by: { $0.published > $1.published }) {
                let name = d.title.isEmpty ? d.feed : d.title
                // Lento dates an article when it arrives if the feed gives no date (or a future one).
                let when = abs(d.published.timeIntervalSince(d.received)) < 1
                    ? "no date in the feed, arrived \(stamp.string(from: d.received))"
                    : "published \(stamp.string(from: d.published)), arrived \(stamp.string(from: d.received))"
                html += "<li><a href=\"lento://article/\(d.id)\">\(esc(name))</a> (\(esc(d.feed))) <small>\(esc(when))</small></li>\n"
            }
            html += "</ul>\n"
        }
        let preview = b.headline.isEmpty ? (b.themes.first?.text ?? "") : b.headline
        return (html, plain.joined(separator: "\n\n"), preview)
    }

    /// A rough size of one full update, for Settings: characters / 4.
    public static func estimatedTokens(items: Int = maxItems) -> Int {
        (system.count + items * (digestCharacters + 90) + 6 * 500) / 4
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
