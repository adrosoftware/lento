// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import AI
@testable import ReaderCore

@Suite struct KeyPointsTests {
    @Test func readsBulletsInAnyStyle() {
        let answer = """
        <think>The user wants points.</think>
        Key points:
        - Lento ships in December.
        * It reads feeds slowly.
        • **Bold** points lose their stars.
        3. Numbered ones work too.
        """
        #expect(AIPrompts.keyPoints(answer) == [
            "Lento ships in December.", "It reads feeds slowly.", "Bold points lose their stars.", "Numbered ones work too.",
        ])
    }

    @Test func stripsThinking() {
        #expect(AIText.clean("<think>a\nb</think>\n\nok") == "ok")
        #expect(AIText.clean("stray</think> answer") == "answer")
        #expect(AIText.clean("plain") == "plain")
    }
}

@Suite struct PriorityTests {
    let cands = [
        AIPriority.Candidate(id: 10, title: "Swift 7 is out", feed: "Swift Blog"),
        AIPriority.Candidate(id: 20, title: "Gardening in winter", feed: "Garden"),
        AIPriority.Candidate(id: 30, title: "Type at scale", feed: "Design"),
    ]

    @Test func parsesScoresAndReasons() {
        let text = """
        1 | 91 | You read most Swift posts
        2 | 12 | "Rarely opened feed."
        garbage line
        #3 | 70/100 | Matches your design reading
        9 | 50 | out of range
        """
        let r = AIPriority.parse(text, candidates: cands)
        #expect(r[10] == AIPriority.Rank(score: 91, reason: "You read most Swift posts"))
        #expect(r[20] == AIPriority.Rank(score: 12, reason: "Rarely opened feed"))
        #expect(r[30]?.score == 70)
        #expect(r.count == 3)
    }

    /// Small local models (qwen3:4b) often drop the bars.
    @Test func parsesAnswersWithoutBars() {
        let text = """
        1. 70 Poetic theme
        2: 15 - Rarely opened feed
        **3** – 88 – Matches your design reading
        """
        let r = AIPriority.parse(text, candidates: cands)
        #expect(r[10] == AIPriority.Rank(score: 70, reason: "Poetic theme"))
        #expect(r[20] == AIPriority.Rank(score: 15, reason: "Rarely opened feed"))
        #expect(r[30] == AIPriority.Rank(score: 88, reason: "Matches your design reading"))
    }

    @Test func ollamaModelListSkipsEmbeddingModels() {
        let json: [String: Any] = ["models": [
            ["name": "qwen3:4b", "capabilities": ["completion", "thinking"]],
            ["name": "nomic-embed-text:latest", "capabilities": ["embedding"]],
            ["name": "llama3.2:latest", "details": ["family": "llama"]],
        ]]
        #expect(Ollama.names(json) == ["llama3.2:latest", "qwen3:4b"])
        #expect(Ollama.root("http://localhost:11434/v1/")?.absoluteString == "http://localhost:11434")
        #expect(Ollama.explain(.network("refused"), model: "x").description == "Ollama isn't running. Open the Ollama app, then try again.")
    }

    @Test func promptListsOnlyTitlesFeedsAndCounts() {
        let p = AIPriority.prompt(interests: [.init(feed: "Swift Blog", opened: 40, readRate: 0.5)],
                                  recentReads: ["Actors explained"], candidates: cands)
        #expect(p.contains("1. [Swift Blog] Swift 7 is out"))
        #expect(p.contains("Swift Blog: 40, 50%"))
        #expect(p.contains("Actors explained"))
    }
}

@Suite struct SmartRuleDraftTests {
    let names = SmartRuleDraft.Names(feeds: [(1, "Daring Fireball"), (2, "Hacker News")],
                                     collections: [(5, "Mac")], tags: [(9, "swift")])

    @Test func turnsAnswerIntoRule() throws {
        let answer = """
        Here you go:
        ```json
        {"name": "Swift on Mac", "match": "all", "includeRead": false,
         "conditions": [
           {"field": "anyText", "op": "contains", "text": "Swift"},
           {"field": "collection", "op": "is", "name": "mac"},
           {"field": "feed", "op": "isNot", "name": "Hacker News"},
           {"field": "published", "op": "inLastDays", "number": 14},
           {"field": "feed", "op": "is", "name": "Nonexistent Blog"}
         ]}
        ```
        """
        let r = try #require(SmartRuleDraft.parse(answer, names: names))
        #expect(r.name == "Swift on Mac")
        #expect(r.rule.includeRead == false)
        #expect(r.rule.root.match == .all)
        #expect(r.rule.root.items.count == 4)
        guard case .condition(let feed) = r.rule.root.items[2] else { Issue.record("not a condition"); return }
        #expect(feed.field == .feed && feed.op == .isNot && feed.refID == 2)
        #expect(r.unknown == ["nonexistent blog"])
    }

    @Test func findsNamesInTextToo() throws {
        // What a small local model really sent: the name in "text", a field word in "name".
        let answer = #"{"match": "Apple", "conditions": [{"field": "collection", "op": "is", "text": "Mac", "name": "collection"}]}"#
        let r = try #require(SmartRuleDraft.parse(answer, names: names))
        guard case .condition(let c) = r.rule.root.items[0] else { Issue.record("not a condition"); return }
        #expect(c.refID == 5 && r.rule.root.match == .all)
    }

    @Test func rejectsAnswersWithoutConditions() {
        #expect(SmartRuleDraft.parse("I can't do that.", names: names) == nil)
        #expect(SmartRuleDraft.parse(#"{"name":"x","conditions":[]}"#, names: names) == nil)
    }
}
