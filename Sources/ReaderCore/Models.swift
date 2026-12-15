// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

public struct Feed: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var url: String
    public var siteURL: String?
    public var title: String
    public var feedDescription: String?
    public var iconURL: String?
    public var collectionID: Int64
    public var note: String?
    public var fullText: Bool
    public var subscribedAt: Date
    public var lastFetchedAt: Date?
    public var lastPostedAt: Date?
    public var lastOpenedAt: Date?
    public var failingSince: Date?
    public var lastError: String?
    /// Failed refreshes in a row; reset by a good one.
    public var failCount: Int = 0
    /// The reader chose "Read as a browser" for this feed: fetch it with Safari's user agent plus Lento's name.
    public var readAsBrowser: Bool = false
    /// Send a notification when this feed has new articles.
    public var notify: Bool = false

    /// Broken: failing for `after` refreshes in a row, so one timeout doesn't flag a feed.
    public func isBroken(after: Int) -> Bool { failingSince != nil && failCount >= max(after, 1) }

    public var displayTitle: String { title.isEmpty ? (URL(string: url)?.host ?? url) : title }

    public init(id: Int64, url: String, siteURL: String? = nil, title: String, feedDescription: String? = nil, iconURL: String? = nil, collectionID: Int64, note: String? = nil, fullText: Bool, subscribedAt: Date, lastFetchedAt: Date? = nil, lastPostedAt: Date? = nil, lastOpenedAt: Date? = nil, failingSince: Date? = nil, lastError: String? = nil) {
        self.id = id; self.url = url; self.siteURL = siteURL; self.title = title; self.feedDescription = feedDescription; self.iconURL = iconURL; self.collectionID = collectionID; self.note = note; self.fullText = fullText; self.subscribedAt = subscribedAt; self.lastFetchedAt = lastFetchedAt; self.lastPostedAt = lastPostedAt; self.lastOpenedAt = lastOpenedAt; self.failingSince = failingSince; self.lastError = lastError
    }
}

public struct FeedCollection: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var name: String
    public var icon: String
    public var parentID: Int64?
    public var sort: Int
    public var collapsed: Bool
    public var isSystem: Bool
    /// Days to keep read articles; nil = use the app default, 0 = keep forever.
    public var retentionDays: Int?

    public init(id: Int64, name: String, icon: String, parentID: Int64? = nil, sort: Int, collapsed: Bool, isSystem: Bool, retentionDays: Int? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.parentID = parentID; self.sort = sort; self.collapsed = collapsed; self.isSystem = isSystem; self.retentionDays = retentionDays
    }
}

public struct Tag: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var name: String

    public init(id: Int64, name: String) { self.id = id; self.name = name }
}

/// A light row for lists — no body text.
public struct ArticleSummary: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var feedID: Int64
    public var feedTitle: String
    public var title: String
    public var preview: String
    public var url: String?
    public var date: Date
    public var read: Bool
    public var starred: Bool

    public var imageURL: String?
    public init(id: Int64, feedID: Int64, feedTitle: String, title: String, preview: String, url: String? = nil, date: Date, read: Bool, starred: Bool, imageURL: String? = nil) {
        self.id = id; self.feedID = feedID; self.feedTitle = feedTitle; self.title = title; self.preview = preview; self.url = url; self.date = date; self.read = read; self.starred = starred
        self.imageURL = imageURL
    }
}

public struct Article: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var feedID: Int64
    public var feedTitle: String
    public var title: String
    public var author: String?
    public var url: String?
    public var content: String
    public var fullContent: String?
    public var date: Date
    public var read: Bool
    public var starred: Bool
    public var enclosureURL: String?
    public var enclosureType: String?
    /// The item's picture from the feed (or the page's og:image), used as the lead image.
    public var imageURL: String?
    public var imageCaption: String?

    public init(id: Int64, feedID: Int64, feedTitle: String, title: String, author: String?, url: String?,
                content: String, fullContent: String?, date: Date, read: Bool, starred: Bool,
                enclosureURL: String? = nil, enclosureType: String? = nil, imageURL: String? = nil, imageCaption: String? = nil) {
        self.imageURL = imageURL; self.imageCaption = imageCaption
        self.id = id; self.feedID = feedID; self.feedTitle = feedTitle; self.title = title
        self.author = author; self.url = url; self.content = content; self.fullContent = fullContent
        self.date = date; self.read = read; self.starred = starred
        self.enclosureURL = enclosureURL; self.enclosureType = enclosureType
    }

    public var isAudio: Bool {
        (enclosureType ?? "").hasPrefix("audio") || [".mp3", ".m4a", ".aac", ".ogg"].contains { (enclosureURL ?? "").lowercased().contains($0) }
    }
}

public enum ArticleSource: Hashable, Sendable {
    case all
    case starred
    case collection(Int64)
    case feed(Int64)
    case tags([Int64], matchAll: Bool)
    case smart(SmartRule)
}

public struct ArticleQuery: Hashable, Sendable {
    public var source: ArticleSource
    public var window: TimeWindow
    public var limit: Int
    public var search: String
    public var unreadOnly: Bool
    public var oldestFirst: Bool
    /// A fixed span (the calendar's chosen day). When set it replaces `window`.
    public var range: Range<Date>?
    /// List muted articles too (they're hidden otherwise).
    public var includeMuted: Bool
    public init(source: ArticleSource, window: TimeWindow = .all, search: String = "",
                unreadOnly: Bool = false, oldestFirst: Bool = false, limit: Int = 600, range: Range<Date>? = nil,
                includeMuted: Bool = false) {
        self.source = source; self.window = window; self.search = search
        self.unreadOnly = unreadOnly; self.oldestFirst = oldestFirst; self.limit = limit; self.range = range
        self.includeMuted = includeMuted
    }
}

/// Per-feed numbers for the feed page and Tidy Up.
public struct FeedHealth: Identifiable, Hashable, Sendable {
    public var id: Int64 { feedID }
    public var feedID: Int64
    public var title: String
    public var url: String
    public var siteURL: String?
    public var subscribedAt: Date
    public var receivedInWindow: Int
    public var openedInWindow: Int
    public var openedTotal: Int
    public var lastOpenedAt: Date?
    public var lastPostedAt: Date?
    public var failingSince: Date?
    public var lastError: String?
    public var articleCount: Int
    public var storageBytes: Int

    public init(feedID: Int64, title: String, url: String, siteURL: String? = nil, subscribedAt: Date,
                receivedInWindow: Int = 0, openedInWindow: Int = 0, openedTotal: Int = 0,
                lastOpenedAt: Date? = nil, lastPostedAt: Date? = nil, failingSince: Date? = nil,
                lastError: String? = nil, articleCount: Int = 0, storageBytes: Int = 0) {
        self.feedID = feedID; self.title = title; self.url = url; self.siteURL = siteURL
        self.subscribedAt = subscribedAt; self.receivedInWindow = receivedInWindow
        self.openedInWindow = openedInWindow; self.openedTotal = openedTotal
        self.lastOpenedAt = lastOpenedAt; self.lastPostedAt = lastPostedAt
        self.failingSince = failingSince; self.lastError = lastError
        self.articleCount = articleCount; self.storageBytes = storageBytes
    }

    /// Share of received articles that were opened, 0...1.
    public var readRate: Double {
        receivedInWindow == 0 ? 0 : Double(openedInWindow) / Double(receivedInWindow)
    }
}

public enum TimeWindow: String, CaseIterable, Hashable, Sendable, Codable {
    case today, week, month, year, all

    public var label: String {
        switch self {
        case .today: "Today"
        case .week: "This week"
        case .month: "This month"
        case .year: "This year"
        case .all: "All"
        }
    }

    public var shortLabel: String {
        switch self {
        case .today: "Today"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .all: "All"
        }
    }

    /// Start of the calendar period containing `now`, or nil for `.all`.
    public func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .today: return calendar.startOfDay(for: now)
        case .week: return calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month: return calendar.dateInterval(of: .month, for: now)?.start
        case .year: return calendar.dateInterval(of: .year, for: now)?.start
        case .all: return nil
        }
    }

    public func contains(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let s = start(now: now, calendar: calendar) else { return true }
        return date >= s
    }
}

extension TimeWindow {
    /// The narrowing offered above feeds, collections and Smart Feeds; none picked is everything.
    public static let scopes: [TimeWindow] = [.today, .week, .month]

    /// The scope after a click on `picked`: the one that's on lets go, back to everything.
    public func toggled(_ picked: TimeWindow) -> TimeWindow {
        picked == self || !Self.scopes.contains(picked) ? .all : picked
    }
}
