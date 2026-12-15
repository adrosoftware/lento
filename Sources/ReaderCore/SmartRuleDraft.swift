// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// "Describe a rule": a sentence turned into a normal Smart Feed rule by the reader's AI. The model
/// answers with a small JSON shape; this file holds the instructions and turns the answer into a
/// SmartRule, resolving feed, collection and tag names to the reader's own. Nothing is saved: the
/// draft fills the rule sheet for the reader to check.
public enum SmartRuleDraft {
    public struct Names: Sendable {
        public var feeds: [(id: Int64, name: String)]
        public var collections: [(id: Int64, name: String)]
        public var tags: [(id: Int64, name: String)]
        public init(feeds: [(id: Int64, name: String)], collections: [(id: Int64, name: String)], tags: [(id: Int64, name: String)]) {
            self.feeds = feeds; self.collections = collections; self.tags = tags
        }
        /// Every name, with its kind: "feed:Hacker News", "collection:Mac", "tag:Later".
        public var all: [String] { feeds.map { "feed:" + $0.name } + collections.map { "collection:" + $0.name } + tags.map { "tag:" + $0.name } }
    }

    public struct Result: Sendable {
        public var name: String
        public var rule: SmartRule
        /// Names the model used that match nothing in the library (shown to the reader).
        public var unknown: [String]
    }

    /// For models held to a fixed shape: the shape says what to fill in, this gives the names.
    public static func guidedSystem(_ names: Names) -> String {
        """
        You turn a reader's description into a filter for their RSS reader. Fill in only what the \
        reader asks for and leave the rest empty, 0 or false. "About X but not Y" means words X and \
        without words Y.
        Feeds: \(names.feeds.map(\.name).prefix(200).joined(separator: "; "))
        Collections: \(names.collections.map(\.name).joined(separator: "; "))
        Tags: \(names.tags.map(\.name).joined(separator: "; "))
        """
    }

    public static func system(_ names: Names) -> String {
        """
        You turn a reader's description into a filter for their RSS reader. Reply with JSON only, \
        no prose, in this shape:
        {"name": "short name", "match": "all" or "any", "includeRead": true or false,
         "conditions": [ {"field": "...", "op": "...", "text": "...", "number": 7, "name": "..."} ]}
        Fields and their ops:
        - anyText, title, body, author, link: containsWord, notContainsWord (whole words: "AI" never matches "Air"; \
        "text" may list alternatives with commas, e.g. "AI, machine learning"), contains, notContains (any part of a \
        word), matches (a regular expression, only when asked); title/body/author/link also beginsWith, is; use "text"; \
        add "matchCase": true only when the reader cares about capital letters
        - feed, collection, tag: is, isNot; use "name", exactly one of the names listed below
        - published: inLastDays; use "number" (days)
        - unread, starred, audio: isTrue, isFalse
        - readingTime: over, under; use "number" (minutes)
        Example: "Swift posts from my Mac collection, not Hacker News, this week" becomes
        {"name": "Swift on Mac", "match": "all", "includeRead": true, "conditions": [
         {"field": "anyText", "op": "containsWord", "text": "Swift"},
         {"field": "collection", "op": "is", "name": "Mac"},
         {"field": "feed", "op": "isNot", "name": "Hacker News"},
         {"field": "published", "op": "inLastDays", "number": 7}]}
        Prefer containsWord for keywords. Use "match": "any" only when the reader says "or". For several \
        keywords that may each match, put them in one containsWord condition separated by commas. Keep it as simple as the description.
        Feeds: \(names.feeds.map(\.name).prefix(300).joined(separator: "; "))
        Collections: \(names.collections.map(\.name).joined(separator: "; "))
        Tags: \(names.tags.map(\.name).joined(separator: "; "))
        """
    }

    struct Raw: Decodable {
        var name: String?
        var match: String?
        var includeRead: Bool?
        var conditions: [RawCondition]?
    }
    struct RawCondition: Decodable {
        var field: String
        var op: String?
        var text: String?
        var number: Int?
        var name: String?
        var matchCase: Bool?
    }

    /// The JSON object inside an answer that may carry code fences or a sentence around it.
    static func jsonObject(in text: String) -> String? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        return String(text[a...b])
    }

    public static func parse(_ answer: String, names: Names) -> Result? {
        guard let json = jsonObject(in: answer),
              let raw = try? JSONDecoder().decode(Raw.self, from: Data(json.utf8)) else { return nil }
        var unknown: [String] = []
        // Small models put the name in "text" or "name"; try both, exact match first.
        func find(_ list: [(id: Int64, name: String)], _ tries: [String?]) -> Int64? {
            let ns = tries.compactMap { $0?.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            for n in ns { if let hit = list.first(where: { $0.name.lowercased() == n }) { return hit.id } }
            for n in ns where n.count > 2 {
                if let hit = list.first(where: { $0.name.lowercased().contains(n) || n.contains($0.name.lowercased()) }) { return hit.id }
            }
            if let n = ns.first { unknown.append(n) }
            return nil
        }
        var items: [SmartItem] = []
        for c in raw.conditions ?? [] {
            guard let field = SmartCondition.Field(rawValue: c.field), field != .ai, field != .smartFeed else { continue }
            var op = c.op.flatMap(SmartCondition.Op.init(rawValue:)) ?? field.ops[0]
            if !field.ops.contains(op) { op = field.ops[0] }
            // A bad pattern from a model would match nothing; whole words are the safe reading.
            if op == .matches, TextMatcher.patternError(c.text ?? "") != nil { op = .containsWord }
            var cond = SmartCondition(field: field, op: op, text: c.text ?? "", number: c.number ?? 7,
                                      matchCase: op.takesCase && (c.matchCase ?? false))
            switch field {
            case .feed: guard let id = find(names.feeds, [c.name, c.text]) else { continue }; cond.refID = id
            case .collection: guard let id = find(names.collections, [c.name, c.text]) else { continue }; cond.refID = id
            case .tag: guard let id = find(names.tags, [c.name, c.text]) else { continue }; cond.refID = id
            case .anyText, .title, .body, .author, .link: if cond.text.isEmpty { continue }
            case .published: cond.op = .inLastDays; cond.number = max(1, c.number ?? 7)
            default: break
            }
            items.append(.condition(cond))
        }
        guard !items.isEmpty else { return nil }
        let rule = SmartRule(root: SmartGroup(match: raw.match == "any" ? .any : .all, items: items),
                             includeRead: raw.includeRead ?? true)
        let name = (raw.name ?? "").trimmingCharacters(in: .whitespaces)
        return Result(name: name.isEmpty ? "New Smart Feed" : String(name.prefix(40)), rule: rule, unknown: unknown)
    }
}
