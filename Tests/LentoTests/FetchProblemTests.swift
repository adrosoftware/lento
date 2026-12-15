// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Testing
@testable import ReaderCore

@Suite struct FetchProblemTests {
    @Test func plainWords() {
        #expect(FetchProblem(raw: "The resource could not be loaded because the App Transport Security policy requires the use of a secure connection.").action == .retry)
        #expect(FetchProblem(raw: "HTTP 404").action == .findFeed)
        #expect(FetchProblem(raw: "HTTP 410").message.contains("isn't a feed"))
        #expect(FetchProblem(raw: "HTTP 403").message.contains("turned Lento away"))
        #expect(FetchProblem(raw: "HTTP 429").action == .none)
        #expect(FetchProblem(raw: "HTTP 522").message.contains("trouble"))
        #expect(FetchProblem(raw: "Not a valid feed any more").action == .findFeed)
        #expect(FetchProblem(raw: "The request timed out.").message.contains("didn't respond"))
        #expect(FetchProblem(raw: "A server with the specified hostname could not be found.").message.contains("doesn't exist"))
        #expect(FetchProblem(raw: "something odd").action == .retry)
    }
}
