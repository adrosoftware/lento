// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Smart Feed text conditions: whole words, patterns, match case, and old rules unchanged.
@Suite struct WordMatchTests {
    let titles = [
        "AI writes the news",           // 0
        "The air in Tokyo",              // 1
        "Thai food guide",               // 2
        "She said no",                   // 3
        "AI-powered kettles",            // 4
        "Why ai is everywhere",          // 5 (lowercase)
        "Machine learning, explained",   // 6
        "Airbnb hosts and AI pricing",   // 7
    ]

    func store() throws -> FeedStore {
        let s = try FeedStore.inMemory()
        let f = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let now = Date()
        let items = titles.enumerated().map { i, t in
            ParsedItem(guid: "\(i)", title: t, url: "https://a.example/\(i)", content: "<p>Body \(i)</p>",
                       published: now.addingTimeInterval(-Double(i) * 3600))
        }
        _ = try s.upsertItems(feedID: f, items: items, now: now)
        return s
    }

    func matched(_ s: FeedStore, _ conds: [SmartCondition], match: SmartGroup.Match = .all) -> Set<String> {
        let rule = SmartRule(root: SmartGroup(match: match, items: conds.map { .condition($0) }))
        return Set(s.articles(ArticleQuery(source: .smart(rule))).map(\.title))
    }

    @Test func wholeWordsSkipAirSaidAndThai() throws {
        let s = try store()
        #expect(matched(s, [SmartCondition(field: .title, op: .containsWord, text: "AI")])
                == [titles[0], titles[4], titles[5], titles[7]])
        #expect(s.count(.smart(SmartRule(root: SmartGroup(items: [.condition(SmartCondition(field: .title, op: .containsWord, text: "AI"))])))) == 4)
    }

    @Test func matchCaseSkipsLowercase() throws {
        let s = try store()
        #expect(matched(s, [SmartCondition(field: .anyText, op: .containsWord, text: "AI", matchCase: true)])
                == [titles[0], titles[4], titles[7]])
    }

    @Test func negationCombinesWithGroups() throws {
        let s = try store()
        let r = matched(s, [SmartCondition(field: .title, op: .containsWord, text: "AI"),
                            SmartCondition(field: .title, op: .notContainsWord, text: "Airbnb")])
        #expect(r == [titles[0], titles[4], titles[5]])
    }

    @Test func phrasesAndAlternatives() throws {
        let s = try store()
        #expect(matched(s, [SmartCondition(field: .title, op: .containsWord, text: "\"machine learning\"")]) == [titles[6]])
        #expect(matched(s, [SmartCondition(field: .title, op: .containsWord, text: "Thai, Tokyo")]) == [titles[1], titles[2]])
    }

    @Test func patterns() throws {
        let s = try store()
        #expect(matched(s, [SmartCondition(field: .title, op: .matches, text: #"^AI\b"#, matchCase: true)]) == [titles[0], titles[4]])
        #expect(matched(s, [SmartCondition(field: .title, op: .matches, text: "(unclosed")]).isEmpty)
        #expect(TextMatcher.patternError("(unclosed") != nil)
        #expect(TextMatcher.patternError(#"\bAI\b"#) == nil)
    }

    /// Rules saved before word matching keep their old meaning.
    @Test func oldRulesAreUnchanged() throws {
        let s = try store()
        let old = #"{"base":{"all":{}},"includeRead":true,"oldestFirst":false,"root":{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","match":"all","items":[{"condition":{"_0":{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FE","field":"title","op":"contains","text":"ai","number":7}}}]}}"#
        let rule = try #require(SmartRule.from(json: old))
        guard case .condition(let c) = rule.root.items.first else { Issue.record("no condition"); return }
        #expect(c.op == .contains && c.matchCase == false)
        // Word-prefix matching as before: "ai" still finds Air and Airbnb.
        let r = Set(s.articles(ArticleQuery(source: .smart(rule))).map(\.title))
        #expect(r.contains(titles[1]) && r.contains(titles[7]) && r.contains(titles[0]))
    }

    @Test func matcherDirectly() {
        func w(_ text: String, _ spec: String, _ c: Bool = false) -> Bool { TextMatcher.matches(text, spec, mode: .word, matchCase: c) }
        #expect(w("AI-powered", "AI"))
        #expect(!w("Air", "AI"))
        #expect(!w("said", "AI"))
        #expect(!w("Thai", "AI"))
        #expect(w("machine-learning tools", "machine learning"))
        #expect(!w("Why ai", "AI", true))
        #expect(w("Café culture", "café"))
    }

    @Test func builderUsesWordMode() {
        let answer = #"{"name":"AI","match":"all","conditions":[{"field":"anyText","op":"containsWord","text":"AI, LLM","matchCase":true},{"field":"title","op":"matches","text":"(bad"}]}"#
        let r = SmartRuleDraft.parse(answer, names: .init(feeds: [], collections: [], tags: []))
        let conds: [SmartCondition] = (r?.rule.root.items ?? []).compactMap { item -> SmartCondition? in if case .condition(let c) = item { return c }; return nil }
        #expect(conds.first?.op == .containsWord && conds.first?.matchCase == true)
        #expect(conds.last?.op == .containsWord)   // a broken pattern falls back to words
    }
}
