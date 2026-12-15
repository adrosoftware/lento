// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A Smart Feed's saved rule, like an Apple Mail Smart Mailbox. Stored as JSON.
public struct SmartRule: Codable, Hashable, Sendable {
    /// The set the conditions narrow down.
    public enum Base: Codable, Hashable, Sendable {
        case all
        case smartFeed(Int64)
        case collection(Int64)
        case tag(Int64)
    }

    public var base: Base
    public var root: SmartGroup
    public var includeRead: Bool
    public var oldestFirst: Bool

    public init(base: Base = .all, root: SmartGroup = SmartGroup(), includeRead: Bool = true, oldestFirst: Bool = false) {
        self.base = base; self.root = root; self.includeRead = includeRead; self.oldestFirst = oldestFirst
    }

    enum CodingKeys: String, CodingKey { case base, root, includeRead, oldestFirst }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = try c.decodeIfPresent(Base.self, forKey: .base) ?? .all
        root = try c.decode(SmartGroup.self, forKey: .root)
        includeRead = try c.decodeIfPresent(Bool.self, forKey: .includeRead) ?? true
        oldestFirst = try c.decodeIfPresent(Bool.self, forKey: .oldestFirst) ?? false
    }

    /// Smart feeds this rule refers to (start-from and "is in smart feed" conditions).
    public var smartFeedReferences: Set<Int64> {
        var out: Set<Int64> = []
        if case .smartFeed(let id) = base { out.insert(id) }
        func walk(_ g: SmartGroup) {
            for item in g.items {
                switch item {
                case .condition(let c): if c.field == .smartFeed, let id = c.refID { out.insert(id) }
                case .group(let sub): walk(sub)
                }
            }
        }
        walk(root)
        return out
    }

    /// Remove every reference to a (deleted) smart feed.
    public mutating func removeReferences(to id: Int64) {
        if base == .smartFeed(id) { base = .all }
        func clean(_ g: SmartGroup) -> SmartGroup {
            var g = g
            g.items = g.items.compactMap { item in
                switch item {
                case .condition(let c): return c.field == .smartFeed && c.refID == id ? nil : item
                case .group(let sub): return .group(clean(sub))
                }
            }
            return g
        }
        root = clean(root)
    }

    public func json() -> String {
        String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self)
    }

    public static func from(json: String) -> SmartRule? {
        try? JSONDecoder().decode(SmartRule.self, from: Data(json.utf8))
    }

    /// A rule that matches a plain search, for "Save as Smart Feed".
    public static func search(_ text: String) -> SmartRule {
        SmartRule(root: SmartGroup(match: .all, items: [.condition(SmartCondition(field: .anyText, op: .contains, text: text))]))
    }
}

public struct SmartGroup: Codable, Hashable, Sendable, Identifiable {
    public enum Match: String, Codable, CaseIterable, Sendable { case all, any }
    public var id: UUID
    public var match: Match
    public var items: [SmartItem]

    public init(id: UUID = UUID(), match: Match = .all, items: [SmartItem] = []) {
        self.id = id; self.match = match; self.items = items
    }
}

public indirect enum SmartItem: Codable, Hashable, Sendable, Identifiable {
    case condition(SmartCondition)
    case group(SmartGroup)

    public var id: UUID {
        switch self {
        case .condition(let c): c.id
        case .group(let g): g.id
        }
    }
}

public struct SmartCondition: Codable, Hashable, Sendable, Identifiable {
    public enum Field: String, Codable, CaseIterable, Sendable {
        case anyText, title, body, author, link
        case feed, collection, tag
        case published
        case unread, starred, tagged, audio
        case readingTime
        case smartFeed
        /// Reserved for a future BYOAI condition ("is about …"). Not offered in the UI yet;
        /// compiles to "matches everything" so older builds still open such rules.
        case ai

        public var label: String {
            switch self {
            case .anyText: "Title or text"
            case .title: "Title"
            case .body: "Text"
            case .author: "Author"
            case .link: "Link"
            case .feed: "Feed"
            case .collection: "Collection"
            case .tag: "Tag"
            case .published: "Published"
            case .unread: "Unread"
            case .starred: "Starred"
            case .tagged: "Tagged"
            case .audio: "Has audio"
            case .readingTime: "Reading time"
            case .smartFeed: "In smart feed"
            case .ai: "AI"
            }
        }

        public var ops: [Op] {
            switch self {
            case .anyText: [.containsWord, .notContainsWord, .contains, .notContains, .matches]
            case .title, .body, .author, .link: [.containsWord, .notContainsWord, .contains, .notContains, .beginsWith, .is, .matches]
            case .feed, .collection, .tag, .smartFeed: [.is, .isNot]
            case .published: [.inLastDays, .between]
            case .unread, .starred, .tagged, .audio: [.isTrue, .isFalse]
            case .readingTime: [.over, .under]
            case .ai: [.contains]
            }
        }

        public static var offered: [Field] { allCases.filter { $0 != .ai } }
    }

    public enum Op: String, Codable, CaseIterable, Sendable {
        case contains, notContains, beginsWith, `is`, isNot
        /// Whole words or phrases; commas separate alternatives.
        case containsWord, notContainsWord
        /// A regular expression.
        case matches
        case inLastDays, between
        case isTrue, isFalse
        case over, under

        public var label: String {
            switch self {
            case .contains: "contains text"
            case .notContains: "doesn't contain text"
            case .containsWord: "contains word"
            case .notContainsWord: "doesn't contain word"
            case .matches: "matches pattern"
            case .beginsWith: "begins with"
            case .is: "is"
            case .isNot: "isn't"
            case .inLastDays: "in the last"
            case .between: "between"
            case .isTrue: "yes"
            case .isFalse: "no"
            case .over: "over"
            case .under: "under"
            }
        }

        /// Text conditions where "Match case" applies.
        public var takesCase: Bool { [.contains, .notContains, .containsWord, .notContainsWord, .matches].contains(self) }
    }

    public var id: UUID
    public var field: Field
    public var op: Op
    public var text: String
    public var number: Int
    public var refID: Int64?
    public var from: Date?
    public var to: Date?
    /// Text conditions: "AI" doesn't match "ai" when set.
    public var matchCase: Bool

    public init(id: UUID = UUID(), field: Field = .title, op: Op = .contains, text: String = "",
                number: Int = 7, refID: Int64? = nil, from: Date? = nil, to: Date? = nil, matchCase: Bool = false) {
        self.id = id; self.field = field; self.op = op; self.text = text
        self.number = number; self.refID = refID; self.from = from; self.to = to; self.matchCase = matchCase
    }

    enum CodingKeys: String, CodingKey { case id, field, op, text, number, refID, from, to, matchCase }

    /// Rules saved before "Match case" existed open unchanged.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        field = try c.decode(Field.self, forKey: .field)
        op = try c.decode(Op.self, forKey: .op)
        text = try c.decode(String.self, forKey: .text)
        number = try c.decode(Int.self, forKey: .number)
        refID = try c.decodeIfPresent(Int64.self, forKey: .refID)
        from = try c.decodeIfPresent(Date.self, forKey: .from)
        to = try c.decodeIfPresent(Date.self, forKey: .to)
        matchCase = try c.decodeIfPresent(Bool.self, forKey: .matchCase) ?? false
    }
}

public struct SmartFeed: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var name: String
    public var icon: String
    public var rule: SmartRule
    public var notify: Bool

    public init(id: Int64, name: String, icon: String, rule: SmartRule, notify: Bool) {
        self.id = id; self.name = name; self.icon = icon; self.rule = rule; self.notify = notify
    }
}

public enum SmartFeedGraph {
    /// True if saving `rule` as feed `id` would make a feed depend on itself.
    public static func createsCycle(id: Int64, rule: SmartRule, others: [Int64: SmartRule]) -> Bool {
        var stack = Array(rule.smartFeedReferences)
        var seen: Set<Int64> = []
        while let cur = stack.popLast() {
            if cur == id { return true }
            guard seen.insert(cur).inserted, let r = others[cur] else { continue }
            stack.append(contentsOf: r.smartFeedReferences)
        }
        return false
    }

    /// References to smart feeds that no longer exist.
    public static func missingReferences(_ rule: SmartRule, existing: Set<Int64>) -> Set<Int64> {
        rule.smartFeedReferences.subtracting(existing)
    }

    /// Feeds whose rules refer to `id`.
    public static func usedBy(_ id: Int64, in feeds: [SmartFeed]) -> [SmartFeed] {
        feeds.filter { $0.id != id && $0.rule.smartFeedReferences.contains(id) }
    }
}

/// Reading time in minutes at ~230 words per minute.
public func readingMinutes(words: Int) -> Int { max(1, Int((Double(words) / 230).rounded())) }
