// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Testing
@testable import ReaderCore

/// Back and forward like a browser, with each place's scroll offset kept.
@Suite struct NavHistoryTests {
    @Test func backAndForward() {
        var h = NavHistory<String>()
        h.visit("brief")
        h.visit("article", leavingScroll: 420)
        #expect(h.canGoBack && !h.canGoForward)
        let b = h.goBack(leavingScroll: 80)
        #expect(b?.place == "brief" && b?.scroll == 420)
        #expect(h.canGoForward)
        let f = h.goForward()
        #expect(f?.place == "article" && f?.scroll == 80)
        #expect(!h.canGoForward)
    }

    @Test func newPlaceDropsForwardPath() {
        var h = NavHistory<String>()
        h.visit("a"); h.visit("b"); h.visit("c")
        _ = h.goBack(); _ = h.goBack()
        h.visit("d")
        #expect(!h.canGoForward)
        #expect(h.back.map(\.place) == ["a"])
        #expect(h.current?.place == "d")
    }

    @Test func samePlaceTwiceCountsOnce() {
        var h = NavHistory<String>()
        h.visit("a"); h.visit("a"); h.visit("b"); h.visit("b")
        #expect(h.back.map(\.place) == ["a"])
    }

    @Test func endsDoNothing() {
        var h = NavHistory<String>()
        #expect(h.goBack() == nil && h.goForward() == nil)
        h.visit("a")
        #expect(h.goBack() == nil)
        #expect(h.current?.place == "a")
    }

    @Test func keepsTheLatestPlaces() {
        var h = NavHistory<Int>(limit: 3)
        for i in 0..<10 { h.visit(i) }
        #expect(h.back.map(\.place) == [6, 7, 8])
    }

    @Test func removedPlacesLeave() {
        var h = NavHistory<String>()
        h.visit("list"); h.visit("gone"); h.visit("list"); h.visit("other")
        h.remove { $0 == "gone" }
        #expect(h.back.map(\.place) == ["list"])
        #expect(h.goBack()?.place == "list")
        #expect(!h.canGoBack)
    }
}

/// Today / Week / Month narrow a list; none picked is everything.
@Suite struct ScopeToggleTests {
    @Test func pickAndLetGo() {
        #expect(TimeWindow.scopes == [.today, .week, .month])
        #expect(TimeWindow.all.toggled(.week) == .week)
        #expect(TimeWindow.week.toggled(.week) == .all)
        #expect(TimeWindow.week.toggled(.today) == .today)
        #expect(TimeWindow.all.toggled(.year) == .all)
    }
}
