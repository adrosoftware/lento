// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import AI
@testable import ReaderCore

/// Apple Intelligence: a provider with no key, and features sized for a model that reads little.
@Suite struct AppleAITests {
    /// Answers with what it was asked, and refuses anything longer than it can read.
    final class SmallModel: AIProvider, @unchecked Sendable {
        let config = AIConfig(kind: .apple)
        let limit: Int
        var asked: [String] = []
        init(limit: Int) { self.limit = limit }
        func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
            let text = messages.map(\.text).joined()
            asked.append(text)
            guard text.count <= limit else { throw AIError.tooLong }
            return AIResult(text: "- point \(asked.count)", inputTokens: text.count / 4, outputTokens: 3, model: "small")
        }
        func embed(_ texts: [String]) async throws -> [[Float]] { [] }
    }

    @Test func appleNeedsNoKeyAndIsSmall() {
        #expect(!AIProviderKind.apple.needsKey && AIProviderKind.apple.smallContext && !AIProviderKind.anthropic.smallContext)
        #expect(AIProviderKind.offered.contains(.apple) == AppleAI.supported)
        if !AppleAI.supported { #expect(AppleAI.status == .olderMacOS) }
        #expect(!AppleAI.Status.turnedOff.plain.isEmpty)
    }

    @Test func longArticlesGoInParts() async throws {
        let m = SmallModel(limit: 6_000)
        let long = String(repeating: "A sentence about the news. ", count: 600)   // ~16,000 characters
        let r = try await m.summarizeInParts(title: "Long", text: long)
        #expect(m.asked.count == 5)               // 4 parts (capped), then the notes
        #expect(m.asked.allSatisfy { $0.count <= 6_000 })
        #expect(r.text == "- point 5" && r.inputTokens > 0)
        let short = SmallModel(limit: 6_000)
        _ = try await short.summarizeInParts(title: "Short", text: "Just a little.")
        #expect(short.asked.count == 1)
    }

    @Test func briefUpdatesAreSmallerForSmallModels() {
        let now = Date()
        let items = (1...30).map { DailyBrief.Item(id: Int64($0), title: "Story \($0)", feed: "F", preview: String(repeating: "word ", count: 100), received: now) }
        #expect(DailyBrief.pick(items, brief: nil, now: now, limit: DailyBrief.smallMaxItems).count == DailyBrief.smallMaxItems)
        let small = DailyBrief.prompt(brief: nil, items: Array(items.prefix(12)), now: now, previewCharacters: DailyBrief.smallPreviewCharacters)
        #expect(small.count + DailyBrief.system.count < AppleAI.contextCharacters)
    }
}

/// Providers with structured answers are asked for those first; the rest answer in text.
@Suite struct GuidedAnswerTests {
    final class Guided: AIProvider, @unchecked Sendable {
        let config = AIConfig(kind: .apple)
        var plainCalls = 0
        func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
            plainCalls += 1; return AIResult(text: "garbled", inputTokens: 0, outputTokens: 0, model: "m")
        }
        func embed(_ texts: [String]) async throws -> [[Float]] { [] }
        func guided(_ shape: AIShape, system: String, prompt: String) async throws -> AIResult? {
            switch shape {
            case .priority: AIResult(text: "1 | 80 | You read most Swift posts\n2 | 20 | Rarely opened", inputTokens: 0, outputTokens: 0, model: "m")
            case .smartRule, .keyPoints, .brief, .digests: AIResult(text: #"{"name":"AI","match":"all","includeRead":true,"conditions":[{"field":"anyText","op":"containsWord","text":"AI"}]}"#,
                                      inputTokens: 0, outputTokens: 0, model: "m")
            }
        }
    }
    final class Plain: AIProvider, @unchecked Sendable {
        let config = AIConfig(kind: .anthropic)
        func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
            AIResult(text: "1 | 50 | ok", inputTokens: 0, outputTokens: 0, model: "m")
        }
        func embed(_ texts: [String]) async throws -> [[Float]] { [] }
    }

    @Test func structuredFirst() async throws {
        let g = Guided()
        let cands = [AIPriority.Candidate(id: 10, title: "a", feed: "f"), AIPriority.Candidate(id: 11, title: "b", feed: "f")]
        let r = try await g.answer(.priority, system: "", prompt: "", maxTokens: 10)
        let ranks = AIPriority.parse(r.text, candidates: cands)
        #expect(ranks[10]?.score == 80 && ranks[11]?.score == 20 && g.plainCalls == 0)
        let rule = try await g.answer(.smartRule(guidedSystem: "", names: []), system: "", prompt: "", maxTokens: 10)
        let d = try #require(SmartRuleDraft.parse(rule.text, names: .init(feeds: [], collections: [], tags: [])))
        #expect(d.name == "AI")
    }

    @Test func plainProvidersAnswerInText() async throws {
        let r = try await Plain().answer(.priority, system: "", prompt: "", maxTokens: 10)
        #expect(r.text == "1 | 50 | ok")
    }
}

#if canImport(FoundationModels)
/// The plain-parts Smart Feed a small model fills in becomes the rule Lento reads.
@Suite struct GuidedFilterTests {
    @Test func partsBecomeARule() throws {
        guard #available(macOS 26, *) else { return }
        let f = GuidedFilter(name: "AI", words: ["AI", "Air"], withoutWords: ["Air"], titleStartsWith: "", author: "", feeds: ["Raven Shelf"],
                             collections: [], tags: [], lastDays: 7, atLeastMinutes: 10, atMostMinutes: 0,
                             unreadOnly: true, starredOnly: false, audioOnly: false, caseSensitive: false)
        let names = SmartRuleDraft.Names(feeds: [(1, "Raven Shelf")], collections: [], tags: [])
        let d = try #require(SmartRuleDraft.parse(f.json(for: "Unread AI but not Air from Raven Shelf this week, over 10 minutes"), names: names))
        let conds = d.rule.root.items.compactMap { item -> SmartCondition? in if case .condition(let c) = item { return c } else { return nil } }
        #expect(conds.contains { $0.op == .containsWord && $0.text == "AI" })          // Air dropped from the words
        #expect(conds.contains { $0.op == .notContainsWord && $0.text == "Air" })
        #expect(conds.contains { $0.field == .readingTime && $0.op == .over })
        #expect(conds.contains { $0.field == .feed })
        #expect(conds.allSatisfy { !$0.matchCase })
        #expect(d.rule.root.match == .all)
        // Fields the sentence never mentions are left out, however the model filled them.
        let junk = GuidedFilter(name: "", words: ["AI"], withoutWords: ["Air"], titleStartsWith: "false", author: "Adro", feeds: ["Raven Shelf"],
                                collections: [], tags: [], lastDays: 7, atLeastMinutes: 10, atMostMinutes: 0,
                                unreadOnly: true, starredOnly: true, audioOnly: true, caseSensitive: true)
        let only = try #require(SmartRuleDraft.parse(junk.json(for: "Swift posts"), names: names))
        let left = only.rule.root.items.compactMap { item -> SmartCondition? in if case .condition(let c) = item { return c } else { return nil } }
        #expect(left.count == 1 && left[0].text == "Swift" && left[0].op == .containsWord)   // the topic, taken from the sentence
        // "about" names the topic when the model leaves it out.
        let bare = GuidedFilter(name: "GuidedFilter", words: [], withoutWords: ["Air"], titleStartsWith: "", author: "", feeds: [], collections: [],
                                tags: [], lastDays: 0, atLeastMinutes: 0, atMostMinutes: 0, unreadOnly: false, starredOnly: false, audioOnly: false, caseSensitive: false)
        let ai = try #require(SmartRuleDraft.parse(bare.json(for: "Articles about AI but not Air"), names: names))
        #expect(ai.name == "Articles about AI")
        #expect(ai.rule.root.items.count == 2)
        // A "feed" the reader doesn't have is the topic, not a feed.
        let topic = GuidedFilter(name: "Swift", words: [], withoutWords: [], titleStartsWith: "", author: "", feeds: ["Swift"], collections: [],
                                 tags: [], lastDays: 7, atLeastMinutes: 0, atMostMinutes: 0, unreadOnly: false, starredOnly: false, audioOnly: false, caseSensitive: false)
        let sw = try #require(SmartRuleDraft.parse(topic.json(for: "Swift posts from this week", names: names.all), names: names))
        #expect(sw.rule.root.items.count == 2)
        let raven = GuidedFilter(name: "x", words: ["Raven", "Shelf"], withoutWords: [], titleStartsWith: "", author: "", feeds: [], collections: [],
                                 tags: [], lastDays: 0, atLeastMinutes: 0, atMostMinutes: 0, unreadOnly: true, starredOnly: false, audioOnly: false, caseSensitive: false)
        let rj = raven.json(for: "Unread articles from Raven Shelf", names: names.all)
        #expect(rj.contains(#""name":"Raven Shelf""#) && !rj.contains("containsWord"), "\(rj)")
        for filled in [[], ["starred"], ["Starred articles about writing"]] {
            let st = GuidedFilter(name: "x", words: filled, withoutWords: [], titleStartsWith: "", author: "", feeds: [], collections: ["Reading & writing"],
                                  tags: [], lastDays: 0, atLeastMinutes: 0, atMostMinutes: 0, unreadOnly: false, starredOnly: true, audioOnly: false, caseSensitive: false)
            let j = st.json(for: "Starred articles about writing", names: ["collection:Reading & writing"])
            #expect(j.contains(#""text":"writing""#), "\(filled): \(j)")
        }
    }
}
#endif

@Suite struct ProviderConsentTests {
    @Test func onlyProvidersOffThisMacNeedConsent() {
        #expect(!AIProviderKind.apple.hosted)
        #expect(!AIProviderKind.ollama.hosted)
        for kind in [AIProviderKind.anthropic, .openai, .google, .openrouter, .custom] {
            #expect(kind.hosted)
            #expect(kind.recipient != "this Mac")
        }
    }
}
