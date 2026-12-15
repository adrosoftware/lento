// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A word, name or address the reader never wants to see. Muted articles are kept, only hidden.
public struct MuteRule: Identifiable, Hashable, Sendable {
    public enum Field: String, CaseIterable, Sendable {
        case anywhere = "any", title, author, link
        public var label: String {
            switch self {
            case .anywhere: "Title or text"
            case .title: "Title"
            case .author: "Author"
            case .link: "Link"
            }
        }
    }
    public var id: Int64
    public var term: String
    public var field: Field
    /// Only this feed; nil for every feed.
    public var feedID: Int64?

    public init(id: Int64 = 0, term: String, field: Field = .anywhere, feedID: Int64? = nil) {
        self.id = id; self.term = term; self.field = field; self.feedID = feedID
    }

    /// The term as typed, trimmed; blank terms never match.
    public var cleanTerm: String { term.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The same test the database runs, for one article (used by tests and previews).
    public func matches(feedID f: Int64, title: String, preview: String, author: String?, url: String?) -> Bool {
        let t = cleanTerm
        guard !t.isEmpty, feedID == nil || feedID == f else { return false }
        func has(_ s: String?) -> Bool { (s ?? "").range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        switch field {
        case .anywhere: return has(title) || has(preview)
        case .title: return has(title)
        case .author: return has(author)
        case .link: return has(url)
        }
    }

    /// One SQL condition (on `articles` aliased `a`) true for articles this rule hides.
    /// `LIKE` ignores ASCII case; the term's own `%` and `_` are escaped.
    public var sql: (clause: String, args: [String])? {
        let t = cleanTerm
        guard !t.isEmpty else { return nil }
        let pattern = "%" + t.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") + "%"
        func like(_ col: String) -> String { "COALESCE(\(col), '') LIKE ? ESCAPE '\\'" }
        var clause: String
        var args: [String]
        switch field {
        case .anywhere: clause = "(\(like("a.title")) OR \(like("a.preview")))"; args = [pattern, pattern]
        case .title: clause = like("a.title"); args = [pattern]
        case .author: clause = like("a.author"); args = [pattern]
        case .link: clause = like("a.url"); args = [pattern]
        }
        if let feedID { clause = "(a.feed_id = \(feedID) AND \(clause))" }
        return (clause, args)
    }
}

/// "Same story once": articles from different feeds that point at the same page, or carry the
/// same headline, shown as one row. No AI; links are compared without tracking bits, and titles
/// by their words.
public enum StoryGroups {
    /// The page an article links to, without scheme, `www.`, tracking parameters, fragment or a trailing slash.
    public static func linkKey(_ raw: String?) -> String? {
        guard let raw, var c = URLComponents(string: raw.trimmingCharacters(in: .whitespaces)), let host = c.host?.lowercased() else { return nil }
        c.queryItems = c.queryItems?.filter { q in
            let n = q.name.lowercased()
            return !(n.hasPrefix("utm_") || ["ref", "ref_src", "fbclid", "gclid", "mc_cid", "mc_eid", "cmpid", "ocid", "source", "via", "at_medium", "at_campaign"].contains(n))
        }
        if c.queryItems?.isEmpty == true { c.queryItems = nil }
        var path = c.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        guard !path.isEmpty || c.query != nil else { return nil }   // a bare home page is no story
        return h + path + (c.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    /// The headline's words, lower-cased, without punctuation or accents.
    public static func titleWords(_ title: String) -> [String] {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Two headlines are the same story when both have at least five words and they share
    /// nearly all of them (90% of the longer one).
    public static func sameTitle(_ a: [String], _ b: [String]) -> Bool {
        guard a.count >= 5, b.count >= 5 else { return false }
        if a == b { return true }
        let sa = Set(a), sb = Set(b)
        let shared = sa.intersection(sb).count
        return Double(shared) >= 0.9 * Double(max(sa.count, sb.count))
    }

    public struct Result: Sendable {
        /// The list with later copies taken out, in the original order.
        public var kept: [ArticleSummary]
        /// For each row kept, the copies folded into it.
        public var copies: [Int64: [ArticleSummary]]
    }

    /// Fold copies into the first row that tells the story (the list's own order decides which).
    /// Copies must be from another feed and within `days` of each other.
    public static func collapse(_ list: [ArticleSummary], days: Double = 3) -> Result {
        var kept: [ArticleSummary] = []
        var copies: [Int64: [ArticleSummary]] = [:]
        var byLink: [String: Int] = [:]          // link key -> index in kept
        var byWord: [String: [Int]] = [:]         // rarest-ish title word -> indexes in kept
        var words: [[String]] = []
        let span = days * 86_400
        for a in list {
            let w = titleWords(a.title)
            let link = linkKey(a.url)
            var into: Int?
            if let link, let i = byLink[link], kept[i].feedID != a.feedID, abs(kept[i].date.timeIntervalSince(a.date)) <= span {
                into = i
            } else if w.count >= 5 {
                let probe = w.max(by: { $0.count < $1.count }) ?? ""
                for i in byWord[probe] ?? [] where kept[i].feedID != a.feedID
                    && abs(kept[i].date.timeIntervalSince(a.date)) <= span && sameTitle(words[i], w)
                    && !(copies[kept[i].id] ?? []).contains(where: { $0.feedID == a.feedID }) {
                    into = i; break
                }
            }
            if let i = into {
                copies[kept[i].id, default: []].append(a)
                continue
            }
            kept.append(a); words.append(w)
            let i = kept.count - 1
            if let link, byLink[link] == nil { byLink[link] = i }
            for word in Set(w) where word.count >= 4 { byWord[word, default: []].append(i) }
        }
        return Result(kept: kept, copies: copies)
    }
}

/// One notification's worth of new articles: a feed's or a Smart Feed's.
public struct NotificationGroup: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case feed(Int64), smart(Int64) }
    public var kind: Kind
    public var name: String
    public var articles: [ArticleSummary]

    public init(kind: Kind, name: String, articles: [ArticleSummary]) {
        self.kind = kind; self.name = name; self.articles = articles
    }

    /// "5 new articles" under the name, or the one article's title.
    public var title: String { name }
    public var body: String {
        articles.count == 1 ? articles[0].title
            : "\(articles.count) new articles: " + articles.prefix(2).map(\.title).joined(separator: " · ")
    }
}
