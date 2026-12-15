// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

public struct TidyThresholds: Codable, Hashable, Sendable {
    /// Look-back window for read statistics.
    public var windowDays: Int = 90
    /// "Rarely read": opened share below this percentage.
    public var rarelyPercent: Double = 5
    /// "Gone quiet": no posts for this many months.
    public var quietMonths: Int = 6
    /// "Broken": fetch failing for this many days in a row.
    public var brokenDays: Int = 7
    /// New subscriptions get this many days before being called "never read".
    public var graceDays: Int = 14

    public init() {}
}

public enum TidyGroup: String, CaseIterable, Hashable, Sendable {
    case neverRead, rarelyRead, goneQuiet, broken, duplicates

    public var title: String {
        switch self {
        case .neverRead: "Never read"
        case .rarelyRead: "Rarely read"
        case .goneQuiet: "Gone quiet"
        case .broken: "Broken"
        case .duplicates: "Duplicates"
        }
    }

    public func explanation(_ t: TidyThresholds) -> String {
        switch self {
        case .neverRead: "Nothing opened in \(t.windowDays) days."
        case .rarelyRead: "Under \(Int(t.rarelyPercent))% of articles opened in \(t.windowDays) days."
        case .goneQuiet: "No new posts in \(t.quietMonths) months."
        case .broken: "Fetching has failed for \(t.brokenDays) days running."
        case .duplicates: "The same feed subscribed more than once (newer copies listed)."
        }
    }

    public var symbol: String {
        switch self {
        case .neverRead: "eye.slash"
        case .rarelyRead: "tortoise"
        case .goneQuiet: "moon.zzz"
        case .broken: "exclamationmark.triangle"
        case .duplicates: "square.on.square"
        }
    }
}

public enum TidyRules {
    public static func classify(_ feeds: [FeedHealth], thresholds t: TidyThresholds = .init(),
                                now: Date = Date(), calendar: Calendar = .current) -> [TidyGroup: [FeedHealth]] {
        var out: [TidyGroup: [FeedHealth]] = [:]
        let day: TimeInterval = 86_400
        let graceCutoff = now.addingTimeInterval(-Double(t.graceDays) * day)
        let quietCutoff = calendar.date(byAdding: .month, value: -t.quietMonths, to: now) ?? now
        let brokenCutoff = now.addingTimeInterval(-Double(t.brokenDays) * day)

        for f in feeds {
            let settled = f.subscribedAt <= graceCutoff
            if settled && f.openedInWindow == 0 && f.receivedInWindow > 0 {
                out[.neverRead, default: []].append(f)
            } else if settled && f.openedInWindow > 0 && f.receivedInWindow > 0
                        && f.readRate * 100 < t.rarelyPercent {
                out[.rarelyRead, default: []].append(f)
            }
            if let last = f.lastPostedAt {
                if last < quietCutoff { out[.goneQuiet, default: []].append(f) }
            } else if f.subscribedAt < quietCutoff {
                out[.goneQuiet, default: []].append(f)
            }
            if let since = f.failingSince, since <= brokenCutoff {
                out[.broken, default: []].append(f)
            }
        }
        let dups = duplicates(feeds)
        if !dups.isEmpty { out[.duplicates] = dups }
        return out
    }

    /// Feeds whose URL matches an older subscription. The oldest copy is kept off the list.
    public static func duplicates(_ feeds: [FeedHealth]) -> [FeedHealth] {
        var seen: [String: FeedHealth] = [:]
        var out: [FeedHealth] = []
        for f in feeds.sorted(by: { ($0.subscribedAt, $0.feedID) < ($1.subscribedAt, $1.feedID) }) {
            let key = normalize(f.url)
            if seen[key] != nil { out.append(f) } else { seen[key] = f }
        }
        return out
    }

    /// Lowercased, scheme-less, www-less, trailing-slash-less URL for comparison.
    public static func normalize(_ url: String) -> String {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["https://", "http://", "feed://"] where s.hasPrefix(p) { s.removeFirst(p.count) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

/// Retention: which read articles may be deleted.
public struct RetentionPolicy: Codable, Hashable, Sendable {
    /// Default days to keep read articles; 0 = forever (the default: nothing goes unless you say so).
    public var defaultDays: Int = 0
    /// Clear downloaded full text after this many days; 0 = keep it forever (the default).
    public var fullTextDays: Int = 0
    public init() {}

    enum CodingKeys: String, CodingKey { case defaultDays, fullTextDays, version }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultDays = (try? c.decode(Int.self, forKey: .defaultDays)) ?? 0
        fullTextDays = (try? c.decode(Int.self, forKey: .fullTextDays)) ?? 0
        // Before version 2 the defaults deleted read articles after 90 days and full text after 30.
        // Settings still at those old defaults move to Forever; a choice the reader made stays.
        if (try? c.decode(Int.self, forKey: .version)) == nil {
            if defaultDays == 90 { defaultDays = 0 }
            if fullTextDays == 30 { fullTextDays = 0 }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(defaultDays, forKey: .defaultDays)
        try c.encode(fullTextDays, forKey: .fullTextDays)
        try c.encode(2, forKey: .version)
    }

    public static let choices = [30, 90, 365, 0]

    public static func label(_ days: Int) -> String {
        switch days {
        case 0: "Forever"
        case 365: "1 year"
        default: "\(days) days"
        }
    }
}
