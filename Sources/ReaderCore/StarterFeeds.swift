// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A starter feed offered during onboarding. The list lives in Resources/starter-feeds.json so it is
/// easy to edit; every URL there was checked to work and to have posted recently.
public struct StarterFeed: Hashable, Sendable, Identifiable, Decodable {
    public let title: String
    public let url: String
    public let site: String
    public let blurb: String
    /// Measured from the feed's item dates when the list was checked.
    public let postsPerWeek: Double?
    /// "links" for roundups that point to other sites (Hacker News, Sidebar).
    public let kind: String?
    public var id: String { url }
    public var isLinks: Bool { kind == "links" }
    /// Lento is for calm reading: a feed that posts more than this many times a week is marked busy.
    public static let busyPerWeek = 40.0
    public var isBusy: Bool { (postsPerWeek ?? 0) > Self.busyPerWeek }
}

public struct StarterTopic: Hashable, Sendable, Identifiable, Decodable {
    public let name: String
    public let icon: String
    /// Ticked on the welcome screen by default (the user can untick).
    public let preselected: Bool
    public let feeds: [StarterFeed]
    public var id: String { name }

    enum CodingKeys: String, CodingKey { case name, icon, preselected, feeds }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decode(String.self, forKey: .icon)
        preselected = try c.decodeIfPresent(Bool.self, forKey: .preselected) ?? false
        feeds = try c.decode([StarterFeed].self, forKey: .feeds)
    }
}

public enum StarterFeeds {
    struct File: Decodable { let topics: [StarterTopic] }

    public static func decode(_ data: Data) throws -> [StarterTopic] {
        try JSONDecoder().decode(File.self, from: data).topics
    }

    /// The list bundled with the app (Contents/Resources/starter-feeds.json).
    public static let topics: [StarterTopic] = {
        guard let url = Bundle.main.url(forResource: "starter-feeds", withExtension: "json"),
              let data = try? Data(contentsOf: url), let topics = try? decode(data) else { return [] }
        return topics
    }()

    /// Feeds ticked by default.
    public static var preselected: Set<String> {
        Set(topics.filter(\.preselected).flatMap { $0.feeds.map(\.url) })
    }
}
