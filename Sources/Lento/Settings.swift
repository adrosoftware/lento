// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import AI

enum Appearance: String, CaseIterable, Codable { case system, light, dark
    var label: String { rawValue.capitalized }
}

enum ReaderFont: String, CaseIterable, Codable { case serif, sans
    var label: String { self == .serif ? "Serif" : "Sans" }
}

/// All preferences, persisted to UserDefaults as one JSON blob.
struct Prefs: Codable, Equatable {
    var appearance: Appearance = .system
    var uiScale: Double = 1
    var sidebarDarkInLight = true
    var colorTheme = "phi"

    var showImages = true
    var showThumbnails = true
    var showPreviews = true
    var readerFont: ReaderFont = .serif
    var readerChars = 68
    var readerSize: Double = 19

    var refreshMinutes = 30
    /// Seconds a feed or article page may take.
    var feedTimeout = 20
    /// A feed shows as broken after this many failed refreshes in a row.
    var brokenAfter = 3
    /// Smart Feeds above Collections in the sidebar (or below the tags).
    var smartFeedsOnTop = true
    /// Show a story once when several feeds carry it.
    var sameStoryOnce = true
    /// Notifications for feeds and Smart Feeds that ask for them. Off until the reader turns it on.
    var notifications = false
    /// List muted articles anyway.
    var showMuted = false
    /// Listen: a chosen voice per language ("en" → voice identifier); missing means the best installed.
    var listenVoices: [String: String] = [:]
    /// Listen: AVSpeechUtterance rate, 0.5 being the system's normal pace.
    var listenRate: Double = 0.5
    /// The "get a Premium voice" tip has been shown once.
    var listenVoiceTipShown = false
    var launchAtLogin = false
    var dockBadge = false
    var menuBarIcon = true
    var menuBarCount = false
    var sortOldestFirst = false
    var unreadOnly = false

    var retention = RetentionPolicy()
    var tidy = TidyThresholds()

    var aiConfig: AIConfig? = nil
    var aiSummaries = true
    var aiLimit = AIUsageLimit()
    var aiSummaryConsent = false
    /// Hosted AI providers the reader agreed to send articles to (AIProviderKind raw values).
    var aiProviderConsent: [String] = []
    /// Feature switch: offer Priority in the sort menu (only when AI is set up).
    var aiPriority = true
    /// The list is sorted by Priority (chosen in the sort menu).
    var sortPriority = false
    var aiPriorityConsent = false
    /// "Today so far" at the top of Today (only when AI is set up).
    var aiBrief = true
    var aiBriefConsent = false
    var aiBriefInterval: DailyBrief.Interval = .twoHours
    /// Only these collections feed the brief; empty for every feed.
    var aiBriefCollections: [Int64] = []
    var aiBriefSkipRead = false
    var hasOnboarded = false

    static let key = "prefs.v1"

    static func load() -> Prefs {
        guard let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode(Prefs.self, from: d) else { return Prefs() }
        return p
    }

    func save() {
        guard Launch.library == nil else { return }   // test and screenshot runs never touch real settings
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Prefs.key) }
    }

    init() {}

    // Tolerant decoding so new fields never reset old preferences.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Prefs()
        appearance = (try? c.decode(Appearance.self, forKey: .appearance)) ?? d.appearance
        uiScale = (try? c.decode(Double.self, forKey: .uiScale)) ?? d.uiScale
        sidebarDarkInLight = (try? c.decode(Bool.self, forKey: .sidebarDarkInLight)) ?? d.sidebarDarkInLight
        colorTheme = (try? c.decode(String.self, forKey: .colorTheme)) ?? d.colorTheme
        showImages = (try? c.decode(Bool.self, forKey: .showImages)) ?? d.showImages
        showThumbnails = (try? c.decode(Bool.self, forKey: .showThumbnails)) ?? d.showThumbnails
        showPreviews = (try? c.decode(Bool.self, forKey: .showPreviews)) ?? d.showPreviews
        readerFont = (try? c.decode(ReaderFont.self, forKey: .readerFont)) ?? d.readerFont
        readerChars = (try? c.decode(Int.self, forKey: .readerChars)) ?? d.readerChars
        readerSize = (try? c.decode(Double.self, forKey: .readerSize)) ?? d.readerSize
        refreshMinutes = (try? c.decode(Int.self, forKey: .refreshMinutes)) ?? d.refreshMinutes
        feedTimeout = (try? c.decode(Int.self, forKey: .feedTimeout)) ?? d.feedTimeout
        brokenAfter = (try? c.decode(Int.self, forKey: .brokenAfter)) ?? d.brokenAfter
        smartFeedsOnTop = (try? c.decode(Bool.self, forKey: .smartFeedsOnTop)) ?? d.smartFeedsOnTop
        sameStoryOnce = (try? c.decode(Bool.self, forKey: .sameStoryOnce)) ?? d.sameStoryOnce
        notifications = (try? c.decode(Bool.self, forKey: .notifications)) ?? d.notifications
        showMuted = (try? c.decode(Bool.self, forKey: .showMuted)) ?? d.showMuted
        listenVoices = (try? c.decode([String: String].self, forKey: .listenVoices)) ?? d.listenVoices
        listenRate = (try? c.decode(Double.self, forKey: .listenRate)) ?? d.listenRate
        listenVoiceTipShown = (try? c.decode(Bool.self, forKey: .listenVoiceTipShown)) ?? d.listenVoiceTipShown
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        dockBadge = (try? c.decode(Bool.self, forKey: .dockBadge)) ?? d.dockBadge
        menuBarIcon = (try? c.decode(Bool.self, forKey: .menuBarIcon)) ?? d.menuBarIcon
        menuBarCount = (try? c.decode(Bool.self, forKey: .menuBarCount)) ?? d.menuBarCount
        sortOldestFirst = (try? c.decode(Bool.self, forKey: .sortOldestFirst)) ?? d.sortOldestFirst
        unreadOnly = (try? c.decode(Bool.self, forKey: .unreadOnly)) ?? d.unreadOnly
        retention = (try? c.decode(RetentionPolicy.self, forKey: .retention)) ?? d.retention
        tidy = (try? c.decode(TidyThresholds.self, forKey: .tidy)) ?? d.tidy
        aiConfig = try? c.decode(AIConfig.self, forKey: .aiConfig)
        aiSummaries = (try? c.decode(Bool.self, forKey: .aiSummaries)) ?? d.aiSummaries
        aiLimit = (try? c.decode(AIUsageLimit.self, forKey: .aiLimit)) ?? d.aiLimit
        aiSummaryConsent = (try? c.decode(Bool.self, forKey: .aiSummaryConsent)) ?? d.aiSummaryConsent
        // A provider set up before this consent existed counts as agreed to.
        aiProviderConsent = (try? c.decode([String].self, forKey: .aiProviderConsent))
            ?? aiConfig.map { $0.kind.hosted ? [$0.kind.rawValue] : [] } ?? []
        aiPriority = (try? c.decode(Bool.self, forKey: .aiPriority)) ?? d.aiPriority
        sortPriority = (try? c.decode(Bool.self, forKey: .sortPriority)) ?? d.sortPriority
        aiPriorityConsent = (try? c.decode(Bool.self, forKey: .aiPriorityConsent)) ?? d.aiPriorityConsent
        aiBrief = (try? c.decode(Bool.self, forKey: .aiBrief)) ?? d.aiBrief
        aiBriefConsent = (try? c.decode(Bool.self, forKey: .aiBriefConsent)) ?? d.aiBriefConsent
        aiBriefInterval = (try? c.decode(DailyBrief.Interval.self, forKey: .aiBriefInterval)) ?? d.aiBriefInterval
        aiBriefCollections = (try? c.decode([Int64].self, forKey: .aiBriefCollections)) ?? d.aiBriefCollections
        aiBriefSkipRead = (try? c.decode(Bool.self, forKey: .aiBriefSkipRead)) ?? d.aiBriefSkipRead
        hasOnboarded = (try? c.decode(Bool.self, forKey: .hasOnboarded)) ?? d.hasOnboarded
    }
}
