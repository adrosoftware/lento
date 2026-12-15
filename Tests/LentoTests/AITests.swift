// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import AI

@Suite struct AITests {
    @Test func factoryNeedsKeyExceptLocal() throws {
        #expect(throws: AIError.self) { try AIFactory.provider(AIConfig(kind: .anthropic), key: nil) }
        #expect(throws: AIError.self) { try AIFactory.provider(AIConfig(kind: .openai), key: "") }
        let local = try AIFactory.provider(AIConfig(kind: .ollama), key: nil)
        #expect(local is OpenAICompatibleProvider)
        #expect(try AIFactory.provider(AIConfig(kind: .anthropic), key: "k") is AnthropicProvider)
        #expect(try AIFactory.provider(AIConfig(kind: .google), key: "k") is GoogleProvider)
        // Custom needs a base URL.
        #expect(throws: AIError.self) { try AIFactory.provider(AIConfig(kind: .custom), key: "k") }
        #expect(try AIFactory.provider(AIConfig(kind: .custom, model: "m", baseURL: "http://localhost:1234/v1"), key: "k") is OpenAICompatibleProvider)
    }

    @Test func usageLimit() {
        var l = AIUsageLimit()
        l.monthlyRequests = 2
        #expect(l.allows(used: 1))
        #expect(!l.allows(used: 2))
        l.monthlyRequests = 0
        #expect(l.allows(used: 10_000))
    }

    @Test func clipKeepsRequestsBounded() {
        let long = String(repeating: "a", count: 100_000)
        #expect(AIPrompts.clip(long).count < 61_000)
        #expect(AIPrompts.clip("short") == "short")
    }

    @Test func errorsAreReadable() {
        #expect(AIError.rejectedKey.description.contains("rejected"))
        #expect(AIError.notConfigured.description.contains("Connect your AI"))
    }
}
