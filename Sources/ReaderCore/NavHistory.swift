// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Back and forward through the places the reader has been, like a browser. A place is whatever
/// the app needs to show it again; each keeps a scroll offset, so going back lands where you were.
public struct NavHistory<Place: Equatable> {
    public struct Entry {
        public var place: Place
        public var scroll: Double
    }

    public private(set) var back: [Entry] = []
    public private(set) var forward: [Entry] = []
    public private(set) var current: Entry?
    public let limit: Int

    public init(limit: Int = 100) { self.limit = limit }

    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }

    /// A new place: the one being left keeps its scroll offset, and the forward path is dropped.
    /// The same place again changes nothing.
    public mutating func visit(_ place: Place, leavingScroll scroll: Double = 0) {
        if let c = current, c.place == place { return }
        if var c = current {
            c.scroll = scroll
            back.append(c)
            if back.count > limit { back.removeFirst(back.count - limit) }
        }
        current = Entry(place: place, scroll: 0)
        forward.removeAll()
    }

    /// The previous place, with where it was scrolled to; the current one goes onto the forward path.
    public mutating func goBack(leavingScroll scroll: Double = 0) -> Entry? {
        guard let prev = back.popLast() else { return nil }
        if var c = current { c.scroll = scroll; forward.append(c) }
        current = prev
        return prev
    }

    public mutating func goForward(leavingScroll scroll: Double = 0) -> Entry? {
        guard let next = forward.popLast() else { return nil }
        if var c = current { c.scroll = scroll; back.append(c) }
        current = next
        return next
    }

    /// Places that are gone (a deleted article, a removed feed) leave the history.
    public mutating func remove(where gone: (Place) -> Bool) {
        back.removeAll { gone($0.place) }
        forward.removeAll { gone($0.place) }
        // Two neighbours that became the same place after a removal count once.
        back = back.reduce(into: []) { out, e in if out.last?.place != e.place { out.append(e) } }
        if let c = current, back.last?.place == c.place { back.removeLast() }
    }
}
