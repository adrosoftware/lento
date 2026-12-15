// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import ReaderCore

/// Compiles a `SmartRule` into a SQL boolean expression over `articles a` joined with `feeds f`.
/// Text conditions on title/body use the FTS5 index; the rest are plain SQL.
public enum SmartRuleCompiler {
    public struct Compiled: Sendable {
        public var sql: String
        public var args: [SQLValue]
    }

    /// Everything compilation needs to resolve references.
    struct Context {
        var cols: [FeedCollection]
        var smart: [Int64: SmartRule]
        var now: Date
        var visiting: Set<Int64> = []
    }

    /// Compile a rule. `smartFeeds` resolves "start from" / "is in smart feed" references by
    /// inlining the referenced rule's SQL (so no lists are materialized). Missing or cyclic
    /// references match nothing for "is in" and everything for "is not in".
    public static func compile(_ rule: SmartRule, collections: [FeedCollection], smartFeeds: [Int64: SmartRule] = [:],
                               now: Date = Date()) -> Compiled {
        var args: [SQLValue] = []
        var ctx = Context(cols: collections, smart: smartFeeds, now: now)
        let sql = full(rule, &ctx, &args)
        return Compiled(sql: sql, args: args)
    }

    /// Base + conditions + read filter: the complete membership test of a rule.
    static func full(_ rule: SmartRule, _ ctx: inout Context, _ args: inout [SQLValue]) -> String {
        var parts: [String] = []
        switch rule.base {
        case .all: break
        case .smartFeed(let id): parts.append(membership(id, &ctx, &args) ?? "0")
        case .collection(let id):
            let ids = FeedStore.descendants(of: id, in: ctx.cols).sorted().map(String.init).joined(separator: ",")
            parts.append("f.collection_id IN (\(ids))")
        case .tag(let id):
            args.append(.int(id)); args.append(.int(id))
            parts.append("(EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id AND t.tag_id = ?) OR EXISTS (SELECT 1 FROM feed_tags t WHERE t.feed_id = a.feed_id AND t.tag_id = ?))")
        }
        parts.append(group(rule.root, &ctx, &args))
        if !rule.includeRead { parts.append("a.read = 0") }
        return "(" + parts.joined(separator: " AND ") + ")"
    }

    /// SQL for "article is in smart feed `id`", or nil if missing or cyclic.
    static func membership(_ id: Int64, _ ctx: inout Context, _ args: inout [SQLValue]) -> String? {
        guard let rule = ctx.smart[id], !ctx.visiting.contains(id) else { return nil }
        ctx.visiting.insert(id)
        defer { ctx.visiting.remove(id) }
        return full(rule, &ctx, &args)
    }

    static func group(_ g: SmartGroup, _ ctx: inout Context, _ args: inout [SQLValue]) -> String {
        let parts = g.items.map { item -> String in
            switch item {
            case .condition(let c): return condition(c, &ctx, &args)
            case .group(let sub): return group(sub, &ctx, &args)
            }
        }
        if parts.isEmpty { return "1" }
        return "(" + parts.joined(separator: g.match == .all ? " AND " : " OR ") + ")"
    }

    static func likeEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    static func fts(_ column: String?, _ text: String) -> String? {
        guard let q = FeedStore.ftsQuery(text) else { return nil }
        guard let column else { return q }
        return "\(column) : (\(q))"
    }

    static func condition(_ c: SmartCondition, _ ctx: inout Context, _ args: inout [SQLValue]) -> String {
        let cols = ctx.cols, now = ctx.now
        let text = c.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch c.field {
        case .anyText, .title, .body:
            let ftsColumn: String? = c.field == .title ? "title" : c.field == .body ? "body" : nil
            // The same text the index holds, for checks it can't make (case, patterns).
            let indexed = ftsColumn ?? "(title || ' ' || body)"
            switch c.op {
            case .contains, .notContains:
                guard let match = fts(ftsColumn, text) else { return "1" }
                args.append(.text(match))
                var inner = "articles_fts MATCH ?"
                if c.matchCase { inner += " AND lento_match(\(indexed), ?, 'sc')"; args.append(.text(text)) }
                let inFTS = "a.id IN (SELECT rowid FROM articles_fts WHERE \(inner))"
                return c.op == .contains ? inFTS : "NOT " + inFTS
            case .containsWord, .notContainsWord:
                // Whole words through the index (no prefix matching): "AI" isn't "Air".
                guard let words = TextMatcher.ftsWords(text) else { return "1" }
                args.append(.text(ftsColumn.map { "\($0) : (\(words))" } ?? words))
                var inner = "articles_fts MATCH ?"
                if c.matchCase { inner += " AND lento_match(\(indexed), ?, 'wc')"; args.append(.text(text)) }
                let inFTS = "a.id IN (SELECT rowid FROM articles_fts WHERE \(inner))"
                return c.op == .containsWord ? inFTS : "NOT " + inFTS
            case .matches:
                guard !text.isEmpty else { return "1" }
                guard TextMatcher.patternError(text) == nil else { return "0" }
                args.append(.text(text))
                return "a.id IN (SELECT rowid FROM articles_fts WHERE lento_match(\(indexed), ?, '\(c.matchCase ? "rc" : "r")'))"
            case .beginsWith, .is:
                guard !text.isEmpty else { return "1" }
                let column = c.field == .body ? "a.preview" : "a.title"
                if c.op == .is { args.append(.text(text)); return "\(column) = ? COLLATE NOCASE" }
                args.append(.text(likeEscape(text) + "%"))
                return "\(column) LIKE ? ESCAPE '\\'"
            default: return "1"
            }
        case .author, .link:
            guard !text.isEmpty else { return "1" }
            let column = c.field == .author ? "COALESCE(a.author, '')" : "COALESCE(a.url, '')"
            func fn(_ mode: String) -> String { args.append(.text(text)); return "lento_match(\(column), ?, '\(mode)\(c.matchCase ? "c" : "")')" }
            switch c.op {
            case .contains where c.matchCase: return fn("s")
            case .notContains where c.matchCase: return "NOT " + fn("s")
            case .contains: args.append(.text("%" + likeEscape(text) + "%")); return "\(column) LIKE ? ESCAPE '\\'"
            case .notContains: args.append(.text("%" + likeEscape(text) + "%")); return "\(column) NOT LIKE ? ESCAPE '\\'"
            case .containsWord: return fn("w")
            case .notContainsWord: return "NOT " + fn("w")
            case .matches: return TextMatcher.patternError(text) == nil ? fn("r") : "0"
            case .beginsWith: args.append(.text(likeEscape(text) + "%")); return "\(column) LIKE ? ESCAPE '\\'"
            case .is: args.append(.text(text)); return "\(column) = ? COLLATE NOCASE"
            default: return "1"
            }
        case .feed:
            guard let id = c.refID else { return "1" }
            args.append(.int(id))
            return c.op == .isNot ? "a.feed_id <> ?" : "a.feed_id = ?"
        case .collection:
            guard let id = c.refID else { return "1" }
            let ids = FeedStore.descendants(of: id, in: cols).sorted().map(String.init).joined(separator: ",")
            return "f.collection_id \(c.op == .isNot ? "NOT IN" : "IN") (\(ids))"
        case .tag:
            guard let id = c.refID else { return "1" }
            args.append(.int(id)); args.append(.int(id))
            let has = "(EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id AND t.tag_id = ?) OR EXISTS (SELECT 1 FROM feed_tags t WHERE t.feed_id = a.feed_id AND t.tag_id = ?))"
            return c.op == .isNot ? "NOT " + has : has
        case .published:
            if c.op == .between {
                var parts: [String] = []
                if let from = c.from { args.append(.double(Calendar.current.startOfDay(for: from).timeIntervalSince1970)); parts.append("a.published_at >= ?") }
                if let to = c.to {
                    let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: to)) ?? to
                    args.append(.double(end.timeIntervalSince1970)); parts.append("a.published_at < ?")
                }
                return parts.isEmpty ? "1" : "(" + parts.joined(separator: " AND ") + ")"
            }
            args.append(.double(now.addingTimeInterval(-Double(max(0, c.number)) * 86_400).timeIntervalSince1970))
            return "a.published_at >= ?"
        case .unread: return c.op == .isFalse ? "a.read = 1" : "a.read = 0"
        case .starred: return c.op == .isFalse ? "a.starred = 0" : "a.starred = 1"
        case .tagged:
            let has = "(EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id) OR EXISTS (SELECT 1 FROM feed_tags t WHERE t.feed_id = a.feed_id))"
            return c.op == .isFalse ? "NOT " + has : has
        case .audio:
            let has = "(a.enclosure_type LIKE 'audio%' OR a.enclosure_url LIKE '%.mp3%' OR a.enclosure_url LIKE '%.m4a%')"
            return c.op == .isFalse ? "NOT COALESCE(\(has), 0)" : has
        case .readingTime:
            args.append(.int(Int64(max(0, c.number) * 230)))
            return c.op == .under ? "a.word_count < ?" : "a.word_count > ?"
        case .smartFeed:
            guard let id = c.refID else { return "1" }
            guard let inner = membership(id, &ctx, &args) else { return c.op == .isNot ? "1" : "0" }
            return c.op == .isNot ? "NOT " + inner : inner
        case .ai:
            return "1"
        }
    }
}
