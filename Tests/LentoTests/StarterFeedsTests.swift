// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct StarterFeedsTests {
    static let file = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/starter-feeds.json")

    @Test func bundledListDecodes() throws {
        let topics = try StarterFeeds.decode(Data(contentsOf: Self.file))
        #expect(topics.count >= 5)
        #expect(topics.first?.name == "From Adro")
        #expect(topics.first?.preselected == true)
        // Only the first group is ticked by default.
        #expect(topics.dropFirst().allSatisfy { !$0.preselected })
        let urls = topics.flatMap { $0.feeds.map(\.url) }
        #expect(Set(urls).count == urls.count, "no feed listed twice")
        #expect(urls.allSatisfy { $0.hasPrefix("https://") })
        let all = topics.flatMap(\.feeds)
        #expect(all.filter(\.isLinks).map(\.title).sorted() == ["Hacker News: Best", "Sidebar"])
    }

    @Test func busyThreshold() throws {
        let json = #"{"topics":[{"name":"T","icon":"x","feeds":[{"title":"A","url":"https://a","site":"a","blurb":"","postsPerWeek":41},{"title":"B","url":"https://b","site":"b","blurb":"","postsPerWeek":12}]}]}"#
        let t = try StarterFeeds.decode(Data(json.utf8))
        #expect(t[0].preselected == false)
        #expect(t[0].feeds[0].isBusy)
        #expect(!t[0].feeds[1].isBusy)
    }
}
