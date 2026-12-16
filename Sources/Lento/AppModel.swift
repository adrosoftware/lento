// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import os
import AppKit
import WebKit
import ServiceManagement
import UserNotifications
import ReaderCore
import Storage
import AI

enum SidebarSelection: Hashable {
    /// Today so far: the day's brief, and the days before it.
    case brief
    case window(TimeWindow)
    case starred
    case collection(Int64)
    case feed(Int64)
    case tags(Set<Int64>)
    case smart(Int64)
    case tidy
    case broken
    case calendar
}

enum Detail: Hashable {
    case article
    case feed(Int64)
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var undo: Bool = false
    /// Offers System Settings' voice downloads (Listen with only a basic voice).
    var getVoices: Bool = false
}

@MainActor @Observable
final class AppModel {
    let store: FeedStore
    private(set) var fetcher = FeedFetcher(session: FeedFetcher.makeSession(timeout: TimeInterval(Prefs.load().feedTimeout)))

    var prefs: Prefs = {
        AppPaths.migrateLegacy()
        if Launch.library == nil { LibraryReset.runIfPending(folder: AppPaths.support, domain: Bundle.main.bundleIdentifier ?? "rocks.adro.lento") }
        return Prefs.load()
    }() { didSet { if prefs != oldValue { prefs.save(); applyPrefs(old: oldValue) } } }
    var themes: [ThemeFile] = ThemeFile.loadAll()
    var poiesisThemesLinked = ThemeFile.linkedPoiesisFolder != nil
    /// macOS's own Light/Dark choice (Auto included), followed live. Read from the app's effective
    /// appearance while Lento isn't forcing one, so a forced Light or Dark never leaks into it.
    var systemDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    @ObservationIgnored nonisolated(unsafe) private var appearanceWatch: NSKeyValueObservation?

    /// System: Lento sets no appearance of its own and every window, sheet, menu and web view follows
    /// macOS. Light or Dark: the whole app is set to it. (SwiftUI's preferredColorScheme can't go back
    /// to "system" once it has forced a scheme, which is why this goes through AppKit.)
    func applyAppearance() {
        guard let app = NSApp else { return }
        switch appearanceOverride ?? prefs.appearance {
        case .system: app.appearance = nil
        case .light: app.appearance = NSAppearance(named: .aqua)
        case .dark: app.appearance = NSAppearance(named: .darkAqua)
        }
        if appearanceWatch == nil {
            appearanceWatch = app.observe(\.effectiveAppearance, options: [.new]) { [weak self] app, _ in
                let dark = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.systemAppearanceChanged(dark: dark) } }
            }
        }
        if app.appearance == nil { systemDark = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    }

    private func systemAppearanceChanged(dark: Bool) {
        guard NSApp?.appearance == nil, systemDark != dark else { return }
        systemDark = dark
    }

    // Sidebar data
    var collections: [FeedCollection] = []
    var feeds: [Feed] = [] { didSet { feedsByID = Dictionary(feeds.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) } }
    @ObservationIgnored private var feedsByID: [Int64: Feed] = [:]
    /// Parsed reader blocks, so a redraw never parses an article's HTML again.
    @ObservationIgnored private var blocksCache: [String: [ContentBlock]] = [:]
    /// Words in each parsed article (same keys as blocksCache), counted off the main thread.
    @ObservationIgnored private var wordsCache: [String: Int] = [:]
    /// One small observable per feed for its refresh spinner: a feed starting or finishing
    /// redraws only its own sidebar row, not the whole sidebar.
    @ObservationIgnored private var activity: [Int64: FeedActivity] = [:]
    func activity(_ id: Int64) -> FeedActivity {
        if let a = activity[id] { return a }
        let a = FeedActivity(); activity[id] = a; return a
    }
    var tags: [Tag] = []
    var smartFeeds: [SmartFeed] = []
    var collectionFilter = ""

    // Selection & list
    var selection: SidebarSelection = .window(.today) {
        didSet {
            guard selection != oldValue else { return }
            scope = .all
            if selection == .brief { loadBrief() }
            reloadArticles()
            // A feed opens on its home page; picking an article replaces it.
            if case .feed(let id) = selection { selectedArticleID = nil; detail = .feed(id) } else { detail = .article }
            // Today so far: today's articles in the list, today's brief (or the latest day's) in the reader.
            if selection == .brief, !navigating, let id = todayBriefID ?? briefList.first?.id { openBriefArticle(id) }
            scheduleVisit()
        }
    }

    /// Show a feed: its articles in the list and its home page in the reader.
    /// Open one of the same story's other copies (from the "Also in" line).
    func openCopy(_ a: ArticleSummary) {
        current = store.article(a.id)
        currentTags = store.tags(forArticle: a.id)
    }

    func openFeed(_ id: Int64) {
        guard id != briefFeedID else { return }
        if selection == .feed(id) { selectedArticleID = nil; detail = .feed(id) } else { selection = .feed(id) }
    }
    var scope: TimeWindow = .all { didSet { if scope != oldValue { reloadArticles() } } }
    var tagMatchAll = true { didSet { reloadArticles() } }
    var search = "" { didSet { if search != oldValue { reloadArticles() } } }
    /// Global search is on: the list shows matches from every article, all time.
    var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
    var searchTerms: [String] { search.split(separator: " ").map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"*")) } }
    /// Bumped by ⌘F to focus the search field.
    /// The ⌘K search window, and the last searches it ran (newest first).
    var searchOpen = false

    /// Something sits over the window (search, palette or a sheet): the window behind is inert.
    var modalOpen: Bool {
        paletteOpen || searchOpen || collectionSheet != nil || addFeedOpen || changingAddress != nil || settingsOpen || onboardingOpen
            || feedSettingsFor != nil || resetOpen
    }
    var recentSearches: [String] = UserDefaults.standard.stringArray(forKey: "LentoRecentSearches") ?? []

    func rememberSearch(_ s: String) {
        recentSearches = Array(([s] + recentSearches.filter { $0.caseInsensitiveCompare(s) != .orderedSame }).prefix(6))
        UserDefaults.standard.set(recentSearches, forKey: "LentoRecentSearches")
    }
    var sidebarHidden = false
    /// The window is too narrow for sidebar, list and reader side by side: the sidebar steps aside
    /// on its own (and comes back when there's room) unless the reader asks for it.
    var narrowWindow = false { didSet { if !narrowWindow { sidebarInNarrow = false } } }
    var sidebarInNarrow = false
    var sidebarShown: Bool { narrowWindow ? sidebarInNarrow : !sidebarHidden }
    func toggleSidebar() { if narrowWindow { sidebarInNarrow.toggle() } else { sidebarHidden.toggle() } }
    var articles: [ArticleSummary] = []
    var selectedArticleID: Int64? { didSet { if selectedArticleID != oldValue { openSelected() } } }
    var current: Article? {
        // Reading aloud stops when another article opens.
        didSet {
            if let id = listeningID, current?.id != id { Listener.shared.stop() }
            if current?.id != oldValue?.id { scheduleVisit() }
        }
    }
    var currentTags: [Tag] = []
    var detail: Detail = .article { didSet { if detail != oldValue { scheduleVisit() } } }

    // Modes & sheets
    var readingMode = false
    /// Feeds whose articles open as the original web page instead of in the reader.
    var webFeeds: Set<Int64> = Set((UserDefaults.standard.array(forKey: "webFeeds") as? [Int]) ?? []).reduce(into: []) { $0.insert(Int64($1)) } {
        didSet { UserDefaults.standard.set(webFeeds.map { Int($0) }, forKey: "webFeeds") }
    }
    var paletteOpen = false
    var addFeedOpen = false
    /// The subscription whose feed address is being changed (the Change Feed Address sheet).
    var changingAddress: Int64?
    var changeAddressInput = ""
    var addFeedInput = ""
    var tagSheetForArticle = false
    var smartEditor: SmartFeed?
    var refreshing = false
    var lastRefreshed: Date?
    var tidySuggestions = 0
    var onboardingOpen = false
    var aboutOpen = false
    /// Settings opens as a modal over the main window (⌘,), like Poiesis.
    var settingsOpen = false
    var settingsCategory: SettingsCategory = .general
    /// Debug/screenshot overrides from launch arguments (`-LentoAppearance dark`), never saved.
    var appearanceOverride: Appearance? = Launch.appearance
    var toast: Toast?
    var lastRemoved: [Int64] = []

    // AI
    var summary: [Int64: String] = [:]
    var summarizing: Set<Int64> = []
    var summaryError: String?
    var summaryConsentPending: Int64?
    var summaryModel: [Int64: String] = [:]
    /// Key points folded to their header line.
    var summaryFolded: Set<Int64> = []
    /// A provider is chosen and has its key: the only state in which any AI control shows.
    var aiReady = false
    var priority: [Int64: AIPriority.Rank] = [:]
    var ranking = false
    var priorityConsentOpen = false
    private var rankTried: Set<Int64> = []

    private var refreshScheduler: NSBackgroundActivityScheduler?
    private var keyMonitor: Any?

    init() {
        do {
            store = try FeedStore(path: AppPaths.database.path)
        } catch {
            // Last resort: keep the app usable in memory and say so.
            store = try! FeedStore.inMemory()
            toast = Toast(text: "Couldn't open the library: \(error)")
        }
        try? store.purgeRemoved()
        #if DEBUG || LENTO_DEV
        if UserDefaults.standard.bool(forKey: "LentoAIApple") {
            prefs.aiConfig = AIConfig(kind: .apple)
            prefs.aiSummaryConsent = true; prefs.aiPriorityConsent = true; prefs.aiBriefConsent = true
        }
        #endif
        if let m = Launch.ollamaModel {
            prefs.aiConfig = AIConfig(kind: .ollama, model: m)
            prefs.aiSummaryConsent = true; prefs.aiPriorityConsent = true; prefs.aiBriefConsent = true
            prefs.sortPriority = Launch.string("LentoSort") == "priority"
        }
        refreshAIReady()
        #if DEBUG || LENTO_DEV
        // -LentoBrief YES: write or update today's brief right away, and print how long it took.
        // -LentoOpenBrief YES: open today's brief (for screenshots).
        if UserDefaults.standard.bool(forKey: "LentoOpenBrief") {
            Task { try? await Task.sleep(for: .seconds(1.2)); self.selection = .brief }
        }
        if UserDefaults.standard.bool(forKey: "LentoOnboardingAI") {
            // Screenshots: onboarding's "Set Up…" for AI.
            Task { try? await Task.sleep(for: .seconds(2)); self.settingsCategory = .ai; self.settingsOpen = true }
        }
        if let q = UserDefaults.standard.string(forKey: "LentoFind") {
            // Screenshots: find in the open article, optionally on to a later match.
            Task {
                try? await Task.sleep(for: .seconds(2.5)); ArticleFind.shared.open(with: q)
                for _ in 0..<UserDefaults.standard.integer(forKey: "LentoFindNext") { try? await Task.sleep(for: .seconds(0.3)); ArticleFind.shared.next() }
            }
        }
        if UserDefaults.standard.bool(forKey: "LentoBrief") {
            Task { try? await Task.sleep(for: .seconds(1)); await self.updateBrief(force: true); print("PERF brief done: \(self.briefError ?? "ok")"); fflush(stdout) }
        }
        #endif
        reloadSidebar()
        reloadArticles()
        scheduleRefresh()
        installKeyMonitor()
        applyAppearance()
        NotificationRouter.shared.model = self
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        checkNotificationStatus()
        HangWatchdog.shared.start()
        fillSearchIndexLater()
        updateTidySuggestions()
        if !prefs.hasOnboarded && !Launch.skipOnboarding { onboardingOpen = true }
        Task {
            if Launch.demo && feeds.isEmpty { await loadDemoFeeds() }
            await refreshAll(); tidyOnLaunch()
            #if DEBUG || LENTO_DEV
            logFeedDiagnostics()
            #endif
        }
    }

    #if DEBUG || LENTO_DEV
    /// Debug and make dev builds only: after the launch refresh, each feed's URL and last error go to the unified
    /// log (subsystem rocks.adro.lento, category diagnostics), so feed problems can be checked
    /// from Terminal with `log show` without opening the sandboxed library.
    func logFeedDiagnostics() {
        let log = Logger(subsystem: "rocks.adro.lento", category: "diagnostics")
        for f in store.feeds() {
            let err = f.lastError ?? ""
            log.notice("LENTODIAG|\(f.url, privacy: .public)|\(f.failingSince == nil ? "ok" : "fail", privacy: .public)|\(err, privacy: .public)")
        }
    }
    #endif

    // MARK: Theme

    var resolvedDark: Bool {
        switch appearanceOverride ?? prefs.appearance {
        case .system: systemDark
        case .light: false
        case .dark: true
        }
    }

    var theme: Theme {
        let file = themes.first { $0.id == prefs.colorTheme } ?? .phi
        let community = file.id == "phi" ? nil : file
        let dark = resolvedDark
        let tokens = dark ? (file.dark ?? Palette.phiDark) : (file.light ?? Palette.phiLight)
        let p = Palette(tokens, fallback: dark ? Palette.phiDark : Palette.phiLight)
        let side = SidePalette.make(dark: dark, communityTheme: community, darkTokens: file.dark ?? [:], lightTokens: file.light ?? [:],
                                    sidebarDark: prefs.sidebarDarkInLight)
        return Theme(p: p, side: side, scale: prefs.uiScale, dark: dark)
    }

    var colorScheme: ColorScheme? {
        switch appearanceOverride ?? prefs.appearance { case .system: nil; case .light: .light; case .dark: .dark }
    }

    private func applyPrefs(old: Prefs) {
        if old.refreshMinutes != prefs.refreshMinutes { scheduleRefresh() }
        if old.launchAtLogin != prefs.launchAtLogin { setLaunchAtLogin(prefs.launchAtLogin) }
        if old.dockBadge != prefs.dockBadge { updateBadge() }
        if old.menuBarIcon != prefs.menuBarIcon || old.menuBarCount != prefs.menuBarCount { updateBadge() }
        if old.appearance != prefs.appearance { applyAppearance() }
        if old.listenVoices != prefs.listenVoices || old.listenRate != prefs.listenRate {
            // Wait for the speed slider to settle, then pick up the paragraph being read.
            retuneTask?.cancel()
            retuneTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                Listener.shared.retune(voices: self.prefs.listenVoices, rate: self.prefs.listenRate)
            }
        }
        if old.aiConfig != prefs.aiConfig { refreshAIReady() }
        if old.feedTimeout != prefs.feedTimeout {
            fetcher = FeedFetcher(session: FeedFetcher.makeSession(timeout: TimeInterval(prefs.feedTimeout)))
        }
        if old.brokenAfter != prefs.brokenAfter, selection == .broken, brokenFeeds.isEmpty { selection = .window(.today) }
        if old.sortOldestFirst != prefs.sortOldestFirst || old.unreadOnly != prefs.unreadOnly
            || old.sortPriority != prefs.sortPriority || old.aiPriority != prefs.aiPriority
            || old.sameStoryOnce != prefs.sameStoryOnce || old.showMuted != prefs.showMuted { reloadArticles() }
    }

    // MARK: Loading

    /// Feeds that failed `prefs.brokenAfter` refreshes in a row.
    var brokenFeeds: [Feed] { feeds.filter { $0.isBroken(after: prefs.brokenAfter) } }

    /// The reader's per-feed "Read as a browser" choice. Turning it on tries the feed again straight away.
    func setReadAsBrowser(_ id: Int64, _ on: Bool) {
        try? store.setFeedReadAsBrowser(id, on)
        reloadSidebar()
        if on { Task { await refresh(feedID: id) } }
    }

    var resetOpen = false
    /// The feed whose settings sheet is open, and the feed waiting for an unsubscribe confirmation.
    var feedSettingsFor: Int64?
    /// The keyboard is in the article (clicked into it, or → / Return from the list): ↑/↓ scroll it.
    var readerFocused = false
    @ObservationIgnored nonisolated(unsafe) private var clickMonitor: Any?
    @ObservationIgnored nonisolated(unsafe) private var navMouseMonitor: Any?
    /// What is typed in the search window.
    var searchDraft = ""
    var confirmUnsubscribe: Int64?

    /// Erase everything and start again from the welcome screen. Website data and (if asked) AI keys
    /// go now; the library folder and preferences go on the relaunch, before anything opens them.
    func resetEverything(removeAIKeys: Bool) async {
        if removeAIKeys { AIKeychain.deleteAll() }
        URLCache.shared.removeAllCachedResponses()
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        LibraryReset.request()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let app = Bundle.main.bundleURL
        // Launch the new copy once this one has gone, so the two never share the library.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open -n \"$0\"", app.path]
        if (try? task.run()) == nil { _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: config) }
        NSApp.terminate(nil)
    }

    func retryBroken() async {
        let ids = brokenFeeds.map(\.id)
        for id in ids { await refresh(feedID: id) }
        let left = brokenFeeds.count
        show(left == 0 ? "All feeds work again." : "\(ids.count - left) fixed, \(left) still broken.")
    }

    func toggleCollapsed(_ id: Int64) {
        // Flip it in memory (only that section redraws) and save it; no full sidebar reload.
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].collapsed.toggle()
        try? store.setCollectionCollapsed(id, collections[i].collapsed)
    }

    func reloadSidebar() {
        HangWatchdog.note("reloadSidebar")
        collections = store.collections()
        feeds = store.feeds()
        tags = store.tags()
        smartFeeds = store.smartFeeds()
        mutes = store.mutes()
    }

    // MARK: Mutes

    var mutes: [MuteRule] = []
    var mutedCount = 0

    func addMute(_ m: MuteRule) {
        guard !m.cleanTerm.isEmpty else { return }
        writeLater({ s in _ = try? s.addMute(m); _ = try? s.applyMutes() }, then: { [weak self] in self?.mutesChanged() })
    }

    func deleteMute(_ id: Int64) {
        mutes.removeAll { $0.id == id }
        writeLater({ s in try? s.deleteMute(id); _ = try? s.applyMutes() }, then: { [weak self] in self?.mutesChanged() })
    }

    private func mutesChanged() {
        mutes = store.mutes()
        mutedCount = store.mutedCount()
        reloadArticles()
    }

    func refreshMutedCount() { mutedCount = store.mutedCount() }

    // MARK: Listen

    /// The article being read aloud, and whether it's paused.
    var listeningID: Int64?
    var listeningPaused = false

    /// The paragraph being read aloud, which the reader marks.
    var listeningBlock: Int?
    @ObservationIgnored private var retuneTask: Task<Void, Never>?

    func toggleListen() {
        let l = Listener.shared
        if l.onChange == nil {
            l.onChange = { [weak self] id, paused in self?.listeningID = id; self?.listeningPaused = paused }
            l.onBlock = { [weak self] b in self?.listeningBlock = b }
        }
        guard let a = current else { l.stop(); return }
        if listeningID == a.id { listeningPaused ? l.resume() : l.pause(); return }
        let blocks = readyBlocks(for: a) ?? HTML.blocks(a.fullContent ?? a.content)
        let v = l.speak(a, blocks: blocks, voices: prefs.listenVoices, rate: prefs.listenRate)
        // Once: with only a basic voice for the language, point to the natural ones.
        if let v, v.quality == .default, !prefs.listenVoiceTipShown, Launch.library == nil {
            prefs.listenVoiceTipShown = true
            show("\(v.name) is a basic voice. Premium voices sound far more natural.", getVoices: true)
        }
    }

    // MARK: Same story

    /// For each row in the list, the same story from other feeds, folded into it.
    var storyCopies: [Int64: [ArticleSummary]] = [:]

    var effectiveWindow: TimeWindow {
        if case .window(let w) = selection { return w }
        if selection == .brief { return .today }
        return scope
    }

    /// What the current selection lists, and whether it reads oldest first.
    var currentSource: (ArticleSource, oldestFirst: Bool)? {
        switch selection {
        case .brief, .window, .calendar: return (.all, prefs.sortOldestFirst)
        case .starred: return (.starred, prefs.sortOldestFirst)
        case .collection(let id): return (.collection(id), prefs.sortOldestFirst)
        case .feed(let id): return (.feed(id), prefs.sortOldestFirst)
        case .tags(let ids): return (.tags(Array(ids).sorted(), matchAll: tagMatchAll), prefs.sortOldestFirst)
        case .smart(let id):
            guard let f = smartFeeds.first(where: { $0.id == id }) else { return nil }
            return (.smart(f.rule), f.rule.oldestFirst)
        case .tidy, .broken: return nil
        }
    }

    var query: ArticleQuery? {
        guard let (source, oldest) = currentSource else { return nil }
        if searching { return ArticleQuery(source: .all, window: .all, search: search, unreadOnly: false, oldestFirst: false, includeMuted: true) }
        if showsCalendar {
            return ArticleQuery(source: source, window: .all, search: search, unreadOnly: prefs.unreadOnly, oldestFirst: oldest,
                                range: calendarDay..<Calendar.current.date(byAdding: .day, value: 1, to: calendarDay)!,
                                includeMuted: prefs.showMuted)
        }
        return ArticleQuery(source: source, window: effectiveWindow, search: search, unreadOnly: prefs.unreadOnly, oldestFirst: oldest,
                            includeMuted: prefs.showMuted)
    }

    // MARK: Calendar

    /// The calendar over the list: on for the Calendar row, or switched on for any list.
    var calendarOn = false { didSet { if calendarOn != oldValue { reloadArticles() } } }
    var showsCalendar: Bool { selection == .calendar || calendarOn }
    /// The chosen day (local midnight) and the month the grid shows.
    var calendarDay = Calendar.current.startOfDay(for: Date()) { didSet { if calendarDay != oldValue { selectedArticleID = nil; reloadArticles() } } }
    var calendarMonth = Calendar.current.dateInterval(of: .month, for: Date())!.start { didSet { if calendarMonth != oldValue { loadDayCounts() } } }
    var dayCounts: [Date: Int] = [:]

    /// The month's weeks, whole, starting on the week's first day (4 to 6 rows).
    var calendarGrid: [Date] {
        let cal = Calendar.current
        let first = calendarMonth
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)!.count
        let start = cal.date(byAdding: .day, value: -lead, to: first)!
        let cells = Int((Double(lead + days) / 7).rounded(.up)) * 7
        return (0..<cells).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }

    func loadDayCounts() {
        HangWatchdog.note("loadDayCounts")
        guard showsCalendar, let (source, _) = currentSource, let first = calendarGrid.first, let last = calendarGrid.last else { dayCounts = [:]; return }
        dayCounts = store.dayCounts(source, from: first, to: Calendar.current.date(byAdding: .day, value: 1, to: last)!, unreadOnly: prefs.unreadOnly)
    }

    func goToDay(_ date: Date) {
        let cal = Calendar.current
        calendarDay = cal.startOfDay(for: date)
        calendarMonth = cal.dateInterval(of: .month, for: date)!.start
        if !showsCalendar { calendarOn = true }
    }

    func shiftMonth(_ by: Int) {
        calendarMonth = Calendar.current.date(byAdding: .month, value: by, to: calendarMonth)!
    }

    func reloadArticles() {
        HangWatchdog.note("reloadArticles")
        guard let q = query else { articles = []; return }
        let found = store.articles(q)
        // One feed's list never repeats itself across feeds; search shows everything.
        var single = false
        if case .feed = q.source { single = true }
        if prefs.sameStoryOnce, !searching, !single {
            let r = StoryGroups.collapse(found)
            articles = r.kept; storyCopies = r.copies
        } else {
            articles = found; storyCopies = [:]
        }
        // The briefs have their own row (Today so far): the day lists hold only articles.
        if selection == .brief || { if case .window = selection { true } else { false } }(), !searching, let b = briefFeedID {
            articles.removeAll { $0.feedID == b }
        }
        if usingPriority { sortByPriority(); Task { await rankUnranked() } }
        if let id = selectedArticleID, !articles.contains(where: { $0.id == id }) { selectedArticleID = nil }
        updateBadge()
        if showsCalendar { loadDayCounts() } else if !dayCounts.isEmpty { dayCounts = [:] }
        findPictures()
    }

    var selectionTitle: String {
        switch selection {
        case .brief: "Today so far"
        case .window(let w): w.label
        case .calendar: "Calendar"
        case .starred: "Starred"
        case .collection(let id): collections.first { $0.id == id }?.name ?? "Collection"
        case .feed(let id): feeds.first { $0.id == id }?.displayTitle ?? "Feed"
        case .tags(let ids): tags.filter { ids.contains($0.id) }.map(\.name).sorted().joined(separator: tagMatchAll ? " + " : " / ")
        case .smart(let id): smartFeeds.first { $0.id == id }?.name ?? "Smart Feed"
        case .tidy: "Tidy Up"
        case .broken: "Broken Feeds"
        }
    }

    /// Reads `feeds` too, so a view showing one feed redraws when that feed changes (the lookup
    /// table itself isn't observed).
    func feed(_ id: Int64) -> Feed? { _ = feeds.isEmpty; return feedsByID[id] }

    /// Reader blocks, with relative links and pictures resolved against the article, then the
    /// feed's site, then the feed URL.
    func blocks(for a: Article) -> [ContentBlock] {
        let f = feed(a.feedID)
        let fromSite = textMode(a.feedID) != .feed && a.fullContent != nil
        let key = "\(a.id)|\(fromSite)|\((fromSite ? a.fullContent! : a.content).count)"
        if let hit = blocksCache[key] { return hit }
        if blocksCache.count > 200 { blocksCache.removeAll(keepingCapacity: true) }
        let out = parseBlocks(a, feed: f, fromSite: fromSite)
        blocksCache[key] = out
        wordsCache[key] = HTML.wordCount(out)
        return out
    }

    /// Bumped when an article finishes parsing in the background, so the reader redraws.
    var blocksTick = 0
    /// Author photos found in articles, by article id.
    var authorPhotos: [Int64: String] = [:]
    @ObservationIgnored private var parsing: Set<String> = []

    /// The article's blocks if they're parsed; otherwise starts parsing off the main thread
    /// (long articles take hundreds of milliseconds) and returns nil until they're ready.
    /// Words in the article's reader text, once it has been parsed (0 until then).
    func readyWords(for a: Article) -> Int {
        _ = readyBlocks(for: a)
        let fromSite = textMode(a.feedID) != .feed && a.fullContent != nil
        return wordsCache["\(a.id)|\(fromSite)|\((fromSite ? a.fullContent! : a.content).count)"] ?? 0
    }

    func readyBlocks(for a: Article) -> [ContentBlock]? {
        _ = blocksTick
        let f = feed(a.feedID)
        let fromSite = textMode(a.feedID) != .feed && a.fullContent != nil
        let key = "\(a.id)|\(fromSite)|\((fromSite ? a.fullContent! : a.content).count)"
        if let hit = blocksCache[key] { return hit }
        guard parsing.insert(key).inserted else { return nil }
        let html = fromSite ? a.fullContent! : a.content
        let base = a.url.flatMap(URL.init(string:))
        let fallbacks = [f?.siteURL.flatMap(URL.init(string:)), f.flatMap { URL(string: $0.url) }]
        let title = a.title, author = a.author
        let aid = a.id
        Task {
            let (out, photo, words) = await Task.detached(priority: .userInitiated) {
                let raw = HTML.blocks(html, baseURL: base, fallbackBases: fallbacks)
                let blocks = Normalize.article(raw, title: title, author: author, fromSite: fromSite)
                return (blocks, Normalize.authorPhoto(raw), HTML.wordCount(blocks))
            }.value
            HangWatchdog.note("reader blocks ready")
            if let photo { authorPhotos[aid] = photo }
            if blocksCache.count > 200 { blocksCache.removeAll(keepingCapacity: true); wordsCache.removeAll(keepingCapacity: true) }
            blocksCache[key] = out
            wordsCache[key] = words
            parsing.remove(key)
            blocksTick &+= 1
        }
        return nil
    }

    private func parseBlocks(_ a: Article, feed f: Feed?, fromSite: Bool) -> [ContentBlock] {
        let b = HTML.blocks(fromSite ? a.fullContent! : a.content, baseURL: a.url.flatMap(URL.init(string:)),
                            fallbackBases: [f?.siteURL.flatMap(URL.init(string:)), f.flatMap { URL(string: $0.url) }])
        return Normalize.article(b, title: a.title, author: a.author, fromSite: fromSite)
    }

    // MARK: Articles

    /// Small writes from clicks (read, star, opened) go to the database off the main thread, in
    /// order, so a refresh that is busy saving never makes a click wait. The UI changes at once.
    @ObservationIgnored nonisolated private let writes = DispatchQueue(label: "rocks.adro.lento.writes", qos: .userInitiated)

    nonisolated func writeLater(_ work: @escaping @Sendable (FeedStore) -> Void, then: (@MainActor @Sendable () -> Void)? = nil) {
        let store = self.store
        writes.async {
            work(store)
            if let then { DispatchQueue.main.async { MainActor.assumeIsolated { then() } } }
        }
    }

    private func openSelected() {
        HangWatchdog.note("openSelected")
        guard let id = selectedArticleID else { current = nil; return }
        detail = .article
        // Reading a story reads the copies folded into it.
        let copies = (storyCopies[id] ?? []).filter { !$0.read }.map(\.id)
        writeLater({ s in try? s.markOpened(id); if !copies.isEmpty { try? s.markRead(copies) } }, then: { [weak self] in self?.updateBadge() })
        if let i = articles.firstIndex(where: { $0.id == id }) { articles[i].read = true }
        if !copies.isEmpty { storyCopies[id] = storyCopies[id]?.map { var c = $0; c.read = true; return c } }
        current = store.article(id)
        currentTags = store.tags(forArticle: id)
        summaryError = nil
        if let a = current, wantsFullText(a) { Task { await loadFullText(articleID: a.id, url: a.url!) } }
        else if let a = current, wantsLeadFigure(a), let u = a.url { Task { await loadLeadFigure(articleID: a.id, url: u) } }
        prefetchFullText(after: id)
    }

    /// How a feed's articles get their text.
    enum TextMode: String, CaseIterable { case automatic, feed, full }

    func textMode(_ feedID: Int64) -> TextMode {
        if feed(feedID)?.fullText == true { return .full }
        return feedTextOnly.contains(feedID) ? .feed : .automatic
    }

    func setTextMode(_ mode: TextMode, feedID: Int64) {
        try? store.setFeedFullText(feedID, mode == .full)
        if mode == .feed { feedTextOnly.insert(feedID) } else { feedTextOnly.remove(feedID) }
        reloadSidebar()
        if let a = current, a.feedID == feedID {
            fullTextFailed.remove(a.id)
            if wantsFullText(a) { Task { await loadFullText(articleID: a.id, url: a.url!) } }
        }
    }

    /// Feeds that send whole posts without pictures (Raven Shelf): the page's lead picture and its
    /// caption are fetched once when the article is opened.
    func wantsLeadFigure(_ a: Article) -> Bool {
        prefs.showImages && a.imageURL == nil && a.originalURL != nil && textMode(a.feedID) != .feed
            && !leadFigureTried.contains(a.id) && HTML.firstImage(a.content, baseURL: nil) == nil
    }

    func loadLeadFigure(articleID: Int64, url: String) async {
        leadFigureTried.insert(articleID)
        guard let page = try? await fetcher.articlePage(of: url) else { return }
        await saveLeadFigure(articleID, page: page)
    }

    /// List pictures for articles whose feed sends none (Raven Shelf, adro.rocks): the page's own
    /// lead picture, looked up in the background a few at a time, once per article (found or not).
    @ObservationIgnored private var pictureQueue: [(id: Int64, url: String)] = []
    @ObservationIgnored private var pictureWorkers = 0

    func findPictures() {
        HangWatchdog.note("findPictures")
        guard prefs.showImages, prefs.showThumbnails, !searching else { return }
        let wanted = store.articlesWantingPicture(articles.prefix(80).map(\.id))
        let queued = Set(pictureQueue.map(\.id))
        pictureQueue += wanted.filter { !queued.contains($0.id) && !leadFigureTried.contains($0.id) }
        while pictureWorkers < 3, !pictureQueue.isEmpty {
            pictureWorkers += 1
            Task { await pictureWorker() }
        }
    }

    private func pictureWorker() async {
        defer { pictureWorkers -= 1 }
        while !pictureQueue.isEmpty {
            let job = pictureQueue.removeFirst()
            leadFigureTried.insert(job.id)
            if let page = try? await fetcher.articlePage(of: job.url) { await saveLeadFigure(job.id, page: page) }
            writeLater { try? $0.markPictureChecked(job.id) }
        }
    }

    func saveLeadFigure(_ articleID: Int64, page: (html: String, url: String)) async {
        HangWatchdog.note("saveLeadFigure")
        let html = page.html, base = URL(string: page.url)
        guard let fig = await Task.detached(priority: .utility, operation: { Readable.leadFigure(html, baseURL: base) }).value,
              let feedID = store.article(articleID)?.feedID,
              store.imageUseCount(feedID: feedID, url: fig.url, except: articleID) == 0 else { return }
        let figURL = fig.url, caption = fig.caption
        writeLater { try? $0.setLeadFigure(articleID, url: figURL, caption: caption) }
        // Show it in the list straight away.
        if let i = articles.firstIndex(where: { $0.id == articleID }), articles[i].imageURL == nil { articles[i].imageURL = fig.url }
        if current?.id == articleID, current?.imageURL == nil || current?.imageURL == fig.url {
            current?.imageURL = fig.url; current?.imageCaption = fig.caption
        }
    }

    /// Full article from the site: always in Full mode; in Automatic mode when the feed only has a teaser.
    func wantsFullText(_ a: Article) -> Bool {
        guard a.fullContent == nil, a.originalURL != nil, !fullTextFailed.contains(a.id) else { return false }
        switch textMode(a.feedID) {
        case .full: return true
        case .feed: return false
        case .automatic: return Readable.looksLikeTeaser(a.content)
        }
    }

    func loadFullText(articleID: Int64, url: String) async {
        HangWatchdog.note("loadFullText")
        guard !fullTextLoading.contains(articleID) else { return }
        fullTextLoading.insert(articleID)
        defer { fullTextLoading.remove(articleID) }
        let fetcher = self.fetcher
        // Heavy work (parsing pages, counting words) runs off the main thread so the window
        // never stalls while articles load in the background.
        let feedHTML = current?.id == articleID ? current!.content : (store.article(articleID)?.content ?? "")
        let feedWords = await Task.detached(priority: .utility) { HTML.wordCount(HTML.blocks(feedHTML)) }.value
        guard let page = try? await fetcher.articlePage(of: url) else { fullTextFailed.insert(articleID); return }
        await saveLeadFigure(articleID, page: page)
        // Lento's extractor also spots members and paywall pages; Mozilla's Readability is preferred
        // for the text unless it found clearly less.
        let pageHTML = page.html
        let own = await Task.detached(priority: .utility) { Readable.extract(pageHTML) }.value
        var html = own.html, words = own.words
        if let r = await ReadabilityRunner.shared.parse(page: page.html, url: page.url) {
            let rHTML = r.html
            let w = await Task.detached(priority: .utility) { HTML.wordCount(HTML.blocks(rHTML)) }.value
            if w >= Int(Double(own.words) * 0.6) { html = r.html; words = w }
        }
        guard !own.isWall, words > max(60, feedWords) else {
            fullTextFailed.insert(articleID)   // members wall, paywall or nothing better: keep the feed text
            return
        }
        let saved = html
        writeLater { try? $0.setFullContent(articleID, saved) }
        fullFromSite.insert(articleID)
        if current?.id == articleID { current?.fullContent = html }
    }

    /// Fetch the next few teaser articles in the background so they open complete.
    func prefetchFullText(after id: Int64) {
        guard let i = articles.firstIndex(where: { $0.id == id }) else { return }
        let next = articles.dropFirst(i + 1).prefix(3).map(\.id)
        Task {
            for nid in next {
                guard let a = store.article(nid), wantsFullText(a), let u = a.url else { continue }
                await loadFullText(articleID: nid, url: u)
            }
        }
    }

    func move(_ delta: Int) {
        guard !articles.isEmpty else { return }
        guard let id = selectedArticleID, let i = articles.firstIndex(where: { $0.id == id }) else {
            selectedArticleID = articles.first?.id; return
        }
        let j = min(max(i + delta, 0), articles.count - 1)
        selectedArticleID = articles[j].id
    }

    func nextUnread() {
        let start = selectedArticleID.flatMap { id in articles.firstIndex { $0.id == id } } ?? -1
        if let next = articles.indices.first(where: { $0 > start && !articles[$0].read }) { selectedArticleID = articles[next].id }
        else { move(1) }
    }

    func toggleStar() {
        guard let id = selectedArticleID, let i = articles.firstIndex(where: { $0.id == id }) else { return }
        articles[i].starred.toggle()
        let on = articles[i].starred
        writeLater { try? $0.setStarred(id, on) }
        current?.starred = articles[i].starred
    }

    func toggleRead() {
        guard let id = selectedArticleID, let i = articles.firstIndex(where: { $0.id == id }) else { return }
        articles[i].read.toggle()
        let read = articles[i].read
        current?.read = read
        writeLater({ try? $0.setRead(id, read) }, then: { [weak self] in self?.updateBadge() })
    }

    /// Feeds forced to show only the feed's own text.
    var feedTextOnly: Set<Int64> = Set(((UserDefaults.standard.array(forKey: "feedTextOnly") as? [Int]) ?? []).map(Int64.init)) {
        didSet { UserDefaults.standard.set(feedTextOnly.map { Int($0) }, forKey: "feedTextOnly") }
    }
    /// Articles whose text came from the site rather than the feed (shown with a small note).
    var fullFromSite: Set<Int64> = []
    var fullTextLoading: Set<Int64> = []
    var leadFigureTried: Set<Int64> = []
    var fullTextFailed: Set<Int64> = []

    var showingWeb: Bool { current.map { webFeeds.contains($0.feedID) && $0.originalURL != nil } ?? false }

    /// Reader or Web for this article's feed; remembered per feed.
    func toggleWebMode() {
        guard let a = current, a.originalURL != nil else { return }
        if webFeeds.contains(a.feedID) { webFeeds.remove(a.feedID) } else { webFeeds.insert(a.feedID) }
    }

    func openInBrowser() {
        guard let s = current?.url ?? articles.first(where: { $0.id == selectedArticleID })?.url, let u = URL(string: s) else { return }
        NSWorkspace.shared.open(u)
    }

    func setArticleTags(_ names: [String]) {
        guard let id = selectedArticleID else { return }
        try? store.setTags(forArticle: id, names: names)
        currentTags = store.tags(forArticle: id)
        tags = store.tags()
    }

    func markAllRead(feedID: Int64? = nil) {
        let ids = articles.map(\.id)
        writeLater({ s in
            if let feedID { try? s.markAllRead(feedID: feedID) } else { try? s.markRead(ids) }
        }, then: { [weak self] in self?.reloadArticles(); self?.reloadSidebar() })
    }

    // MARK: Feeds

    /// Swap a subscription's feed address for one that was checked to be a feed. Nil on success,
    /// otherwise a plain sentence for the sheet.
    func changeFeedAddress(_ id: Int64, to found: DiscoveredFeed) -> String? {
        let url = found.url.absoluteString
        guard (try? store.changeFeedURL(id, to: url)) == true else {
            return "Another subscription already uses that address."
        }
        reloadSidebar()
        Task { await refresh(feedID: id) }
        show("Feed address updated.")
        return nil
    }

    func discoverAll(_ input: String) async throws -> [DiscoveredFeed] {
        let fetcher = self.fetcher
        return try await fetcher.discoverAll(input)
    }

    func discover(_ input: String) async throws -> DiscoveredFeed {
        let fetcher = self.fetcher
        return try await fetcher.discover(input)
    }

    @discardableResult
    func subscribe(_ d: DiscoveredFeed, collectionID: Int64? = nil, title: String? = nil, quiet: Bool = false) -> Int64? {
        if let existing = store.feed(url: d.url.absoluteString) {
            if !quiet { show("Already subscribed to \(existing.displayTitle).") }
            return existing.id
        }
        do {
            let id = try store.addFeed(url: d.url.absoluteString, parsed: d.feed, title: title, collectionID: collectionID)
            try store.recordFetchSuccess(id, etag: nil, lastModified: nil)
            if !quiet { reloadSidebar(); reloadArticles() }
            return id
        } catch { show("Couldn't subscribe: \(error)"); return nil }
    }

    func unsubscribe(_ ids: [Int64], backup: Bool = true) {
        if backup { writeBackup(ids) }
        try? store.removeFeeds(ids)
        lastRemoved = ids; lastDeleted = []
        if case .feed(let f) = selection, ids.contains(f) { selection = .window(.today) }
        if case .feed(let f) = detail, ids.contains(f) { detail = .article }
        reloadSidebar(); reloadArticles()
        show(ids.count == 1 ? "Unsubscribed." : "Removed \(ids.count) feeds.", undo: true)
    }

    /// Articles deleted last, for Undo.
    @ObservationIgnored var lastDeleted: [(feedID: Int64, guid: String)] = []

    /// Delete the selected article (and the copies of the same story from other feeds that its
    /// row stands for). It never comes back when the feed refreshes; Undo or Recently Deleted
    /// put it back.
    func deleteArticles(_ ids: [Int64]? = nil) {
        let picked = ids ?? selectedArticleID.map { [$0] } ?? []
        guard !picked.isEmpty else { return }
        let copies = picked.flatMap { (storyCopies[$0] ?? []).map(\.id) }
        let all = picked + copies
        let keys = all.compactMap { id -> (feedID: Int64, guid: String)? in
            guard let r = try? store.db.query("SELECT feed_id, guid FROM articles WHERE id = ?", id).first,
                  let f = r.int("feed_id"), let g = r.string("guid") else { return nil }
            return (f, g)
        }
        // Keep the place in the list: select the next article.
        let next: Int64? = {
            guard let last = picked.last, let i = articles.firstIndex(where: { $0.id == last }) else { return nil }
            return articles.dropFirst(i + 1).first(where: { !picked.contains($0.id) })?.id
                ?? articles.prefix(i).last(where: { !picked.contains($0.id) })?.id
        }()
        if let l = listeningID, all.contains(l) { Listener.shared.stop() }
        // A brief is Lento's own: deleting it removes that day's brief, with nothing to hold back.
        let briefs = all.filter { store.isBrief(articleID: $0) }
        if !briefs.isEmpty {
            for id in briefs {
                guard let g = try? store.db.query("SELECT guid FROM articles WHERE id = ?", id).first?.string("guid"), g.hasPrefix("brief-") else { continue }
                let day = String(g.dropFirst(6))
                try? store.deleteBrief(day: day)
                if day == DailyBrief.day(Date()) { dismissBrief(); brief = nil }
            }
            if briefs.count == all.count {
                selectedArticleID = next
                reloadArticles()
                show("Brief deleted")
                return
            }
        }
        do { try store.deleteArticles(all.filter { !briefs.contains($0) }) } catch { show("Couldn't delete: \(error.localizedDescription)"); return }
        lastDeleted = keys; lastRemoved = []
        selectedArticleID = next
        reloadArticles(); reloadSidebar(); updateBadge()
        let n = picked.count
        let text = (n == 1 ? "Article deleted" : "\(n) articles deleted") + (copies.isEmpty ? "" : copies.count == 1 ? ", with its copy from another feed" : ", with \(copies.count) copies from other feeds")
        show(text, undo: true)
    }

    func undoDelete() {
        guard !lastDeleted.isEmpty else { return }
        let ids = (try? store.restoreDeleted(lastDeleted)) ?? []
        lastDeleted = []
        toast = nil
        reloadArticles(); reloadSidebar(); updateBadge()
        if let first = ids.first { selectedArticleID = first }
    }

    /// Undo in the toast and ⌘Z: whatever was removed last.
    func undoLast() {
        if !lastDeleted.isEmpty { undoDelete() } else { undoRemove() }
    }

    func undoRemove() {
        guard !lastRemoved.isEmpty else { return }
        try? store.restoreFeeds(lastRemoved)
        lastRemoved = []
        toast = nil
        reloadSidebar(); reloadArticles()
    }

    @discardableResult
    func writeBackup(_ ids: [Int64]) -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = AppPaths.backups.appendingPathComponent("removed-\(stamp).opml")
        let xml = OPML.export(store.opmlTree(only: Set(ids)), title: "\(AppPaths.appName) backup")
        return (try? xml.write(to: url, atomically: true, encoding: .utf8)) != nil ? url : nil
    }

    func refreshAll() async {
        guard !refreshing else { return }
        refreshing = true
        let store = self.store, fetcher = self.fetcher, feeds = store.feeds()
        let added = await Task.detached { await Refresher.refresh(feeds, store: store, fetcher: fetcher, progress: Self.progress(self)) }.value
        refreshing = false
        activity.values.forEach { $0.loading = false }
        lastRefreshed = Date()
        let t0 = CACurrentMediaTime()
        reloadSidebar()
        let t1 = CACurrentMediaTime()
        if added > 0 { reloadArticles() }
        sendNotifications()
        if briefAvailable { Task { await updateBrief() } }
        let t2 = CACurrentMediaTime()
        updateTidySuggestions()
        #if DEBUG || LENTO_DEV
        if UserDefaults.standard.bool(forKey: "LentoPerf") {
            print(String(format: "PERF after refresh: sidebar %.0f ms, articles+smart %.0f ms, tidy %.0f ms", (t1-t0)*1000, (t2-t1)*1000, (CACurrentMediaTime()-t2)*1000))
        }
        #endif
    }


    nonisolated static func progress(_ model: AppModel) -> @Sendable (Int64, Bool) async -> Void {
        { [weak model] id, loading in
            await MainActor.run {
                guard let model else { return }
                HangWatchdog.note("refresh progress")
                model.activity(id).loading = loading
            }
        }
    }

    var statusLine: String {
        if refreshing { return "Refreshing…" }
        if feeds.isEmpty { return "No feeds yet" }
        let n = feeds.count
        let when = lastRefreshed.map { "updated " + $0.formatted(.relative(presentation: .named)) } ?? "not refreshed yet"
        return "\(n) feed\(n == 1 ? "" : "s") · \(when)"
    }

    func updateTidySuggestions() {
        let h = store.health(windowDays: prefs.tidy.windowDays)
        let groups = TidyRules.classify(h, thresholds: prefs.tidy)
        tidySuggestions = Set(groups.values.flatMap { $0.map(\.feedID) }).count
    }

    func refresh(feedID: Int64) async {
        guard let f = feed(feedID) else { return }
        let store = self.store, fetcher = self.fetcher
        _ = await Task.detached { await Refresher.refresh([f], store: store, fetcher: fetcher, progress: Self.progress(self)) }.value
        reloadSidebar(); reloadArticles()
    }

    private func scheduleRefresh() {
        refreshScheduler?.invalidate()
        refreshScheduler = nil
        guard prefs.refreshMinutes > 0 else { return }
        let s = NSBackgroundActivityScheduler(identifier: "\(Bundle.main.bundleIdentifier ?? "rocks.adro.lento").refresh")
        s.repeats = true
        s.interval = TimeInterval(prefs.refreshMinutes * 60)
        s.tolerance = s.interval / 5
        s.qualityOfService = .utility
        s.schedule { [weak self] done in
            Task { @MainActor in
                await self?.refreshAll()
                done(.finished)
            }
        }
        refreshScheduler = s
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            show("Couldn't change Launch at login: \(error.localizedDescription)")
        }
    }

    func updateBadge() {
        let n = Int((try? store.db.scalarInt("SELECT COUNT(*) FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.read = 0 AND a.muted = 0 AND f.removed_at IS NULL AND f.kind = 0")) ?? 0)
        let label: String? = prefs.dockBadge && n > 0 ? "\(n)" : nil
        if NSApp?.dockTile.badgeLabel != label { NSApp?.dockTile.badgeLabel = label }
        updateMenuBar(unread: n)
    }

    /// Hands the menu bar only what it shows, and only when it changes, so the app's scenes
    /// aren't rebuilt on every refresh.
    func updateMenuBar(unread: Int? = nil) {
        let m = MenuBarState.shared
        if m.onToggle == nil { m.onToggle = { [weak self] on in if self?.prefs.menuBarIcon != on { self?.prefs.menuBarIcon = on } } }
        if m.shown != prefs.menuBarIcon { m.shown = prefs.menuBarIcon }
        if let unread, m.unread != unread {
            m.unread = unread
        }
        let count = prefs.menuBarCount ? m.unread : 0
        if m.count != count { m.count = count }
        guard prefs.menuBarIcon, unread != nil else { return }
        let rows = (try? store.db.query("""
            SELECT a.id, a.feed_id, a.title FROM articles a JOIN feeds f ON f.id = a.feed_id
            WHERE a.read = 0 AND a.muted = 0 AND f.removed_at IS NULL
            ORDER BY a.published_at DESC LIMIT 5
            """)) ?? []
        let items = rows.compactMap { r -> MenuBarState.Item? in
            guard let id = r.int("id"), let f = r.int("feed_id") else { return nil }
            let t = r.string("title") ?? "Untitled"
            return .init(id: id, feedID: f, title: t.count > 60 ? String(t.prefix(57)) + "…" : t)
        }
        if m.items != items { m.items = items }
    }

    // MARK: OPML

    func importOPML(from url: URL) {
        do {
            let nodes = try OPML.parse(try Data(contentsOf: url))
            let added = try store.importOPML(nodes)
            reloadSidebar()
            show("Imported \(added.count) feed\(added.count == 1 ? "" : "s").")
            Task { await refreshAll() }
        } catch { show("That OPML file couldn't be read.") }
    }

    func exportOPML() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(AppPaths.appName) Subscriptions.opml"
        panel.allowedContentTypes = [.init(filenameExtension: "opml") ?? .xml]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let xml = OPML.export(store.opmlTree(), title: "\(AppPaths.appName) subscriptions")
        try? xml.write(to: url, atomically: true, encoding: .utf8)
    }

    func chooseOPMLToImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "opml") ?? .xml, .xml]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importOPML(from: url)
    }

    // MARK: Collections & tags

    /// Opens the New Collection sheet; nothing is created until it's saved.
    func newCollection(parent: Int64? = nil) { collectionSheet = .new(parent: parent) }
    var collectionSheet: CollectionSheetMode?

    func saveCollection(_ mode: CollectionSheetMode, name: String, icon: String, feeds: Set<Int64>) {
        let id: Int64
        switch mode {
        case .new(let parent):
            guard let made = try? store.createCollection(name: name, icon: icon, parentID: parent) else { return }
            id = made
        case .edit(let existing):
            id = existing
            try? store.renameCollection(id, to: name)
            try? store.setCollectionIcon(id, icon)
            // Feeds taken out go back to Unsorted.
            for f in self.feeds where f.collectionID == id && !feeds.contains(f.id) {
                try? store.setFeedCollection(f.id, store.unsortedID)
            }
        }
        for f in feeds { try? store.setFeedCollection(f, id) }
        reloadSidebar(); reloadArticles()
        if case .new = mode { selection = .collection(id) }
    }
    var renamingCollection: Int64?

    func handleDrop(_ payload: String, onto collectionID: Int64?) -> Bool {
        let parts = payload.split(separator: ":")
        guard parts.count == 2, let id = Int64(parts[1]) else { return false }
        switch parts[0] {
        case "feed":
            try? store.setFeedCollection(id, collectionID ?? store.unsortedID)
        case "collection":
            guard (try? store.moveCollection(id, under: collectionID)) == true else { return false }
        default: return false
        }
        reloadSidebar(); reloadArticles()
        return true
    }

    func toggleTag(_ id: Int64, extend: Bool) {
        if extend, case .tags(var set) = selection {
            if set.contains(id) { set.remove(id) } else { set.insert(id) }
            selection = set.isEmpty ? .window(.today) : .tags(set)
        } else {
            selection = .tags([id])
        }
    }

    // MARK: Smart feeds

    func saveSmartFeed(_ f: SmartFeed) -> String? {
        do {
            let id = try store.saveSmartFeed(f)
            reloadSidebar()
            selection = .smart(id)
            reloadArticles()
            if f.notify { enableNotifications() }
            return nil
        } catch {
            return "\(error)"
        }
    }

    func deleteSmartFeed(_ id: Int64) {
        try? store.deleteSmartFeed(id)
        if selection == .smart(id) { selection = .window(.today) }
        reloadSidebar()
    }

    func duplicateSmartFeed(_ f: SmartFeed) {
        var copy = f
        copy.id = 0
        copy.name = f.name + " copy"
        _ = saveSmartFeed(copy)
    }

    func smartFeedNeedsAttention(_ f: SmartFeed) -> Bool {
        !SmartFeedGraph.missingReferences(f.rule, existing: Set(smartFeeds.map(\.id))).isEmpty
    }

    // MARK: Notifications

    /// What macOS allows: unknown until asked, then allowed or denied (changed in System Settings).
    var notificationStatus: UNAuthorizationStatus = .notDetermined

    func checkNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let status = s.authorizationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { self.notificationStatus = status } }
        }
    }

    /// Turn notifications on, asking macOS the first time. Only ever asked from a switch the reader flips.
    func enableNotifications() {
        if !prefs.notifications { prefs.notifications = true }
        if UserDefaults.standard.object(forKey: Self.notifiedKey) == nil { markAllNotified() }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.checkNotificationStatus() } }
        }
    }

    func setFeedNotify(_ id: Int64, _ on: Bool) {
        try? store.setFeedNotify(id, on)
        reloadSidebar()
        if on { enableNotifications() }
    }

    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? "rocks.adro.lento"
        if let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") { NSWorkspace.shared.open(u) }
    }

    nonisolated static let notifiedKey = "notifiedUpToArticle"

    /// Nothing older than now is news: start counting from the newest article.
    private func markAllNotified() {
        UserDefaults.standard.set(Int(store.maxArticleID()), forKey: Self.notifiedKey)
    }

    /// After a refresh: one notification per feed or Smart Feed with something new, never one per article.
    private func sendNotifications() {
        guard prefs.notifications else { return }
        let last = Int64(UserDefaults.standard.integer(forKey: Self.notifiedKey))
        let maxID = store.maxArticleID()
        guard maxID > last else { return }
        UserDefaults.standard.set(Int(maxID), forKey: Self.notifiedKey)
        let groups = store.notificationBatch(afterID: last, smartFeeds: smartFeeds)
        for g in groups.prefix(6) {
            let c = UNMutableNotificationContent()
            c.title = g.title
            c.body = g.body
            c.threadIdentifier = "\(g.kind)"
            var info: [String: Any] = [:]
            switch g.kind {
            case .feed(let id): info["feed"] = Int(id)
            case .smart(let id): info["smart"] = Int(id)
            }
            if g.articles.count == 1 { info["article"] = Int(g.articles[0].id) }
            c.userInfo = info
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "lento-\(g.kind)-\(maxID)", content: c, trigger: nil))
        }
    }

    /// A click on a notification: that article, or the feed's or Smart Feed's list.
    func openFromNotification(_ info: [AnyHashable: Any]) {
        NSApp.activate()
        if let s = info["smart"] as? Int { selection = .smart(Int64(s)) }
        else if let f = info["feed"] as? Int { selection = .feed(Int64(f)) }
        if let a = info["article"] as? Int {
            if !articles.contains(where: { $0.id == Int64(a) }) { reloadArticles() }
            selectedArticleID = Int64(a)
            detail = .article
        }
    }

    // MARK: Tidy

    func tidyOnLaunch() {
        _ = try? store.applyRetention(defaultDays: prefs.retention.defaultDays)
        _ = try? store.clearFullText(olderThanDays: prefs.retention.fullTextDays)
    }

    func tidyNow(vacuum: Bool) {
        ThumbnailStore.shared.trim()
        let n = (try? store.applyRetention(defaultDays: prefs.retention.defaultDays)) ?? 0
        let c = (try? store.clearFullText(olderThanDays: prefs.retention.fullTextDays)) ?? 0
        URLCache.shared.removeAllCachedResponses()
        if vacuum { try? store.vacuum() }
        reloadArticles()
        show("Removed \(n) old article\(n == 1 ? "" : "s"), cleared \(c) cached page\(c == 1 ? "" : "s")\(vacuum ? ", compacted the library" : "").")
    }

    // MARK: AI

    var aiConfigured: Bool { aiReady }

    /// Read the Keychain once (not on every redraw); call after the provider or its key changes.
    func refreshAIReady() {
        guard let c = prefs.aiConfig else { aiReady = false; return }
        aiReady = c.kind == .apple ? AppleAI.status == .ready : (!c.kind.needsKey || !(AIKeychain.load(c.kind) ?? "").isEmpty)
        if !aiReady { priority = [:] }
    }

    var canSummarize: Bool { aiReady && prefs.aiSummaries }
    var canPrioritize: Bool { aiReady && prefs.aiPriority }
    var usingPriority: Bool { canPrioritize && prefs.sortPriority && prefs.aiPriorityConsent }

    /// The sort menu's choice; Priority asks once what it sends before it turns on.
    enum SortChoice: Hashable { case newest, oldest, priority }
    var sortChoice: SortChoice {
        get { usingPriority ? .priority : (prefs.sortOldestFirst ? .oldest : .newest) }
        set {
            switch newValue {
            case .priority:
                if prefs.aiPriorityConsent { prefs.sortPriority = true } else { priorityConsentOpen = true }
            case .newest: prefs.sortPriority = false; prefs.sortOldestFirst = false
            case .oldest: prefs.sortPriority = false; prefs.sortOldestFirst = true
            }
        }
    }

    func acceptPriorityConsent() {
        priorityConsentOpen = false
        prefs.aiPriorityConsent = true
        prefs.sortPriority = true
    }

    /// "Describe a rule": the reader's sentence, turned into a draft rule for the rule sheet.
    enum RuleDraft { case draft(SmartRuleDraft.Result), failed(String) }

    func draftSmartRule(_ sentence: String) async -> RuleDraft {
        guard aiReady else { return .failed(AIError.notConfigured.description) }
        guard prefs.aiLimit.allows(used: store.aiUsage().requests) else { return .failed(AIError.usageLimitReached.description) }
        let names = SmartRuleDraft.Names(feeds: feeds.map { ($0.id, $0.displayTitle) },
                                         collections: collections.map { ($0.id, $0.name) },
                                         tags: tags.map { ($0.id, $0.name) })
        do {
            let p = try aiProvider()
            var r = try await p.answer(.smartRule(guidedSystem: SmartRuleDraft.guidedSystem(names), names: names.all), system: SmartRuleDraft.system(names), prompt: sentence, maxTokens: 8192)
            // Small models miss now and then: one more try.
            if SmartRuleDraft.parse(r.text, names: names) == nil, p.config.kind.smallContext {
                r = try await p.answer(.smartRule(guidedSystem: SmartRuleDraft.guidedSystem(names), names: names.all), system: SmartRuleDraft.system(names), prompt: sentence, maxTokens: 8192)
            }
            try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
            guard let d = SmartRuleDraft.parse(r.text, names: names) else {
                return .failed("Couldn't turn that into a rule. Try naming words, feeds or tags to match.")
            }
            return .draft(d)
        } catch {
            return .failed((error as? AIError)?.description ?? error.localizedDescription)
        }
    }

    /// Ranked first by score, the rest by date as before.
    func sortByPriority() {
        let ids = articles.map(\.id).filter { priority[$0] == nil }
        for (id, raw) in store.aiCached(articleIDs: ids, kind: "priority") {
            if let r = try? JSONDecoder().decode(AIPriority.Rank.self, from: Data(raw.utf8)) { priority[id] = r }
        }
        let byDate = articles
        articles = byDate.enumerated().sorted { a, b in
            let sa = a.element.read ? -2 : (priority[a.element.id]?.score ?? -1)
            let sb = b.element.read ? -2 : (priority[b.element.id]?.score ?? -1)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
    }

    /// Rank the unread articles that have no score yet, 15 at a time, re-sorting after each batch.
    func rankUnranked() async {
        guard usingPriority, !ranking else { return }
        let todo = articles.filter { !$0.read && priority[$0.id] == nil && !rankTried.contains($0.id) && !isBrief($0) }.prefix(120)
        guard !todo.isEmpty else { return }
        ranking = true
        defer {
            ranking = false
            // Articles that arrived while this ran (a refresh) get their turn next.
            if articles.contains(where: { !$0.read && priority[$0.id] == nil && !rankTried.contains($0.id) }) {
                Task { await rankUnranked() }
            }
        }
        let interests = store.health(windowDays: 90).filter { $0.openedTotal > 0 }
            .sorted { $0.openedTotal > $1.openedTotal }
            .map { AIPriority.Interest(feed: $0.title, opened: $0.openedTotal, readRate: $0.readRate) }
        let recent = store.recentlyReadTitles()
        let size = prefs.aiConfig?.kind.smallContext == true ? 12 : 15
        for start in stride(from: 0, to: todo.count, by: size) {
            guard usingPriority else { return }
            guard prefs.aiLimit.allows(used: store.aiUsage().requests) else { show(AIError.usageLimitReached.description); return }
            let batch = Array(todo)[start..<min(start + size, todo.count)]
            let cands = batch.map { AIPriority.Candidate(id: $0.id, title: $0.title.isEmpty ? $0.preview : $0.title, feed: $0.feedTitle) }
            cands.forEach { rankTried.insert($0.id) }
            do {
                let p = try aiProvider()
                let r = try await p.answer(.priority, system: AIPriority.system,
                                           prompt: AIPriority.prompt(interests: interests, recentReads: recent, candidates: cands),
                                           maxTokens: 8192)   // a ceiling: local models think at length first
                try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
                for (id, rank) in AIPriority.parse(r.text, candidates: cands) {
                    priority[id] = rank
                    if let d = try? JSONEncoder().encode(rank) {
                        try? store.aiStore(articleID: id, kind: "priority", model: r.model, result: String(decoding: d, as: UTF8.self))
                    }
                }
                let sel = selectedArticleID
                sortByPriority()
                selectedArticleID = sel
            } catch AIError.refused {
                continue   // the model turned this group down: it stays by date, the rest go on
            } catch {
                show("Priority sort: \((error as? AIError)?.description ?? error.localizedDescription)")
                return
            }
        }
    }

    // MARK: Today brief

    var brief: DailyBrief.Brief?
    var briefWorking = false
    /// While a brief is written in passes: "Writing brief… 2 of 5".
    var briefProgress: String?
    var briefError: String?
    var briefCollapsed = false
    /// The day the reader closed the card (it comes back the next day).
    var briefDismissedDay: String? = UserDefaults.standard.string(forKey: "briefDismissedDay")
    /// Articles waiting for the next update.
    var briefPending = 0

    var briefAvailable: Bool { aiReady && prefs.aiBrief }
    /// The hidden feed holding the briefs as articles.
    @ObservationIgnored lazy var briefFeedID: Int64? = try? store.briefFeedID()
    /// Today's entry in the lists.
    var todayBriefID: Int64?

    func isBrief(_ a: ArticleSummary) -> Bool { a.feedID == briefFeedID }
    func isBrief(_ a: Article) -> Bool { a.feedID == briefFeedID }

    func loadBrief(now: Date = Date()) {
        let today = DailyBrief.day(now)
        if brief?.day != today { brief = store.brief(day: today); try? store.retitleBriefs(now: now) }
        if let b = brief, UserDefaults.standard.bool(forKey: "LentoBriefLog") {
            briefLog.debug("brief \(b.day, privacy: .public) updated \(b.updatedAt, privacy: .public) seen \(b.seen.map(String.init).joined(separator: ","), privacy: .public) themes \(b.themes.map(\.title).joined(separator: " | "), privacy: .public)")
        }
        briefPending = DailyBrief.pick(briefCandidates(now: now), brief: brief, now: now).count
        syncBriefEntry(now: now)
    }

    /// Make sure today's entry is in the lists (an invitation to start, before the first brief),
    /// unless the reader deleted it today.
    func syncBriefEntry(now: Date = Date()) {
        let today = DailyBrief.day(now)
        guard briefAvailable, briefDismissedDay != today else { todayBriefID = nil; return }
        if let id = store.briefArticleID(day: today) { todayBriefID = id; return }
        if let b = brief, !b.isEmpty { writeBriefEntry(b, unread: true, now: now); return }
        todayBriefID = try? store.writeBriefArticle(day: today, title: DailyBrief.title(day: today, now: now), html: "", plain: "",
                                                     preview: "A short brief of today's articles, kept up to date as new ones arrive.",
                                                     at: now, unread: true)
        if todayBriefID != nil, case .window = selection { reloadArticles() }
    }

    func writeBriefEntry(_ b: DailyBrief.Brief, unread: Bool, now: Date = Date()) {
        let ids = b.themes.flatMap(\.articleIDs) + b.updates.flatMap { $0.lines.flatMap(\.articleIDs) }
        let a = DailyBrief.article(b, sources: store.briefLinkSources(ids), details: store.briefSourceDetails(b.seen))
        todayBriefID = try? store.writeBriefArticle(day: b.day, title: DailyBrief.title(day: b.day, now: now), html: a.html, plain: a.plain,
                                                     preview: a.preview, at: b.updatedAt, unread: unread)
        reloadArticles()
        // The brief open in the reader shows the new text, also when it isn't a row in the list
        // (Today so far lists today's articles, not the briefs).
        if let id = todayBriefID, selectedArticleID == id || current?.id == id { current = store.article(id) }
    }

    /// A link in the brief: lento://article/123.
    func openLentoURL(_ url: URL) -> Bool {
        guard url.scheme == "lento", url.host == "article", let id = Int64(url.lastPathComponent) else { return false }
        openBriefArticle(id)
        return true
    }

    private var briefLog: Logger { Logger(subsystem: "rocks.adro.lento", category: "brief") }

    func briefCandidates(now: Date) -> [DailyBrief.Item] {
        let start = Calendar.current.startOfDay(for: now)
        let items = store.briefCandidates(since: start, collections: prefs.aiBriefCollections, skipRead: prefs.aiBriefSkipRead)
        // For checking what the brief would use (off unless -LentoBriefLog YES):
        // `log stream --level debug --predicate 'subsystem == "rocks.adro.lento"'`.
        if UserDefaults.standard.bool(forKey: "LentoBriefLog") {
            briefLog.debug("brief candidates since \(start, privacy: .public): \(items.count, privacy: .public)")
            for it in items {
                briefLog.debug("brief item \(it.id, privacy: .public) published \(it.published, privacy: .public) received \(it.received, privacy: .public) [\(it.feed, privacy: .public)] \(it.title, privacy: .public)")
            }
        }
        return items
    }

    /// A story heading or source in the brief: the article in the list, or on its own when the list
    /// doesn't hold it. Back (⌘[) returns to the brief where it was.
    func openBriefArticle(_ id: Int64) {
        if articles.contains(where: { $0.id == id }) {
            selectedArticleID = id
        } else if let a = store.article(id) {
            // Not in the list (a brief, an older article): nothing there stays highlighted.
            if selectedArticleID != nil { selectedArticleID = nil }
            current = a; currentTags = store.tags(forArticle: id)
            if !a.read { writeLater({ s in try? s.markOpened(id) }, then: { [weak self] in self?.updateBadge() }) }
        }
        detail = .article
    }

    func dismissBrief() {
        let d = DailyBrief.day(Date())
        briefDismissedDay = d
        UserDefaults.standard.set(d, forKey: "briefDismissedDay")
        todayBriefID = nil
    }

    func showBriefAgain() {
        briefDismissedDay = nil
        UserDefaults.standard.removeObject(forKey: "briefDismissedDay")
        syncBriefEntry()
        if selection == .brief { reloadArticles() } else { selection = .brief }
        if let id = todayBriefID { openBriefArticle(id) }
    }

    /// Briefs, newest day first.
    var briefList: [ArticleSummary] {
        guard let f = briefFeedID else { return [] }
        return store.articles(ArticleQuery(source: .feed(f), window: .all, limit: 400))
    }

    /// The brief a day before (-1) or after (+1) the one showing.
    func adjacentBrief(_ by: Int) -> ArticleSummary? {
        guard let a = current, isBrief(a) else { return nil }
        let list = briefList
        guard let i = list.firstIndex(where: { $0.id == a.id }) else { return nil }
        let j = i - by   // newest first: an earlier day is further down
        return list.indices.contains(j) ? list[j] : nil
    }

    func showAdjacentBrief(_ by: Int) {
        guard let b = adjacentBrief(by) else { return }
        openBriefArticle(b.id)
    }

    /// Unread briefs, for the sidebar row.
    var unreadBriefs: Int {
        _ = articles.count
        guard let f = briefFeedID else { return 0 }
        return (try? store.db.query("SELECT COUNT(*) AS n FROM articles WHERE feed_id = ? AND read = 0", f).first?.int("n")).flatMap { Int($0) } ?? 0
    }

    /// Bring the brief up to date with the articles that arrived since the last update. By itself
    /// (after a refresh) it runs at most once per interval and not in Low Power Mode; `force` is
    /// the reader asking.
    func updateBrief(force: Bool = false, fresh: Bool = false, now: Date = Date()) async {
        guard briefAvailable, !briefWorking else { return }
        loadBrief(now: now)
        // Rewrite: today's brief from scratch, from every article published today.
        if fresh { brief = nil; briefPending = DailyBrief.pick(briefCandidates(now: now), brief: nil, now: now).count }
        guard force || prefs.aiBriefConsent else { return }
        if !force, briefDismissedDay == DailyBrief.day(now) { return }
        if !force, ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        let small = prefs.aiConfig?.kind.smallContext == true
        let limit = small ? DailyBrief.smallMaxItems : DailyBrief.maxItems
        // The day's first brief, or a rewrite, covers the whole day: in passes when it doesn't fit
        // in one request. Updates after it send only what's new.
        if brief == nil || brief?.isEmpty == true {
            let all = DailyBrief.pick(briefCandidates(now: now), brief: nil, now: now, limit: .max)
            if all.count > limit {
                guard DailyBrief.due(brief: nil, now: now, interval: prefs.aiBriefInterval, newCount: all.count, force: force) else { return }
                guard prefs.aiLimit.allows(used: store.aiUsage().requests) else { briefError = AIError.usageLimitReached.description; return }
                await briefInPasses(all, limit: limit, small: small, now: now)
                return
            }
        }
        let items = DailyBrief.pick(briefCandidates(now: now), brief: brief, now: now, limit: limit)
        guard DailyBrief.due(brief: brief, now: now, interval: prefs.aiBriefInterval, newCount: items.count, force: force) else {
            if force && items.isEmpty { briefError = nil }
            return
        }
        guard prefs.aiLimit.allows(used: store.aiUsage().requests) else { briefError = AIError.usageLimitReached.description; return }
        prefs.aiBriefConsent = true
        briefWorking = true
        briefError = nil
        defer { briefWorking = false }
        let started = Date()
        do {
            let p = try aiProvider()
            let preview = small ? DailyBrief.smallPreviewCharacters : DailyBrief.previewCharacters
            // A model that reads little at once gets the new articles in smaller groups when they don't fit.
            let started2 = Date()
            let digested = try await withDigests(items, provider: p, small: small)
            let digestSeconds = Date().timeIntervalSince(started2)
            var batch = digested, r: AIResult
            while true {
                do {
                    r = try await p.answer(.brief, system: DailyBrief.system,
                                           prompt: DailyBrief.prompt(brief: brief, items: batch, now: now, previewCharacters: preview),
                                           maxTokens: 8192)   // a ceiling: local models think at length first
                    break
                } catch AIError.tooLong where batch.count > 2 {
                    batch = Array(batch.prefix(batch.count / 2))
                }
            }
            let items = batch   // the rest goes in the next update
            // A local model that ignored the format gets one more try, with its answer and a reminder.
            let known = Set(items.map(\.id)).union(brief?.day == DailyBrief.day(now) ? brief?.seen ?? [] : [])
            if !DailyBrief.readable(r.text, known: known) {
                let prompt = DailyBrief.prompt(brief: brief, items: items, now: now, previewCharacters: small ? DailyBrief.smallPreviewCharacters : DailyBrief.previewCharacters)
                if let again = try? await p.chat(system: DailyBrief.system,
                                                 messages: [AIMessage(.user, prompt), AIMessage(.assistant, AIClipText.withoutThinking(r.text)),
                                                            AIMessage(.user, DailyBrief.formatReminder)], maxTokens: 8192) {
                    try? store.aiRecordUsage(input: again.inputTokens, output: again.outputTokens)
                    if DailyBrief.readable(again.text, known: known) || DailyBrief.merge(r.text, into: brief, items: items, now: now, model: r.model) == nil {
                        r = again
                    }
                }
            }
            try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
            #if DEBUG || LENTO_DEV
            if let path = UserDefaults.standard.string(forKey: "LentoBriefAnswer") { try? r.text.write(toFile: path, atomically: true, encoding: .utf8) }
            #endif
            guard let merged = DailyBrief.merge(r.text, into: brief, items: items, now: now, model: r.model) else {
                let declined = ["i apologize", "i cannot", "i can't", "i'm unable", "i am unable", "sorry"].contains { r.text.lowercased().hasPrefix($0) }
                briefError = declined ? "The model declined to write a brief of these articles. Apple's on-device model turns down some content, such as song lyrics and poems."
                                      : "The brief couldn't be read from the answer. Try again, or another model in Settings › AI."
                return
            }
            try? store.saveBrief(merged)
            brief = merged
            briefPending = 0
            writeBriefEntry(merged, unread: selectedArticleID != todayBriefID || selectedArticleID == nil)
            #if DEBUG || LENTO_DEV
            if UserDefaults.standard.bool(forKey: "LentoBrief") {
                print(String(format: "PERF brief: %d articles, %.1f s (digests %.1f s), %d in / %d out tokens", items.count, Date().timeIntervalSince(started),
                             digestSeconds, r.inputTokens, r.outputTokens)); fflush(stdout)
            }
            #endif
            _ = started; _ = digestSeconds
        } catch {
            briefError = (error as? AIError)?.description ?? error.localizedDescription
        }
    }

    /// The whole day for a model that reads little at once: each group of articles becomes a few
    /// stories, the stories are grouped again while they don't fit, and the brief is written from
    /// them. Its sources are every article the stories stand for.
    func briefInPasses(_ all: [DailyBrief.Item], limit: Int, small: Bool, now: Date) async {
        prefs.aiBriefConsent = true
        briefWorking = true
        briefError = nil
        let total = DailyBrief.passCount(all.count, size: limit)
        var step = 0
        func progress(_ what: String) { briefProgress = "\(what)… \(min(step + 1, total)) of \(total)" }
        defer { briefWorking = false; briefProgress = nil }
        let started = Date()
        do {
            let p = try aiProvider()
            let preview = small ? DailyBrief.smallPreviewCharacters : DailyBrief.previewCharacters
            briefProgress = "Reading \(all.count) articles…"
            let digested = try await withDigests(all, provider: p, small: small)
            let digestSeconds = Date().timeIntervalSince(started)
            var model = ""
            // One request: the stories (or brief) for these items, or nil when the answer can't be read.
            func write(_ items: [DailyBrief.Item]) async throws -> DailyBrief.Brief? {
                let r = try await p.answer(.brief, system: DailyBrief.system,
                                           prompt: DailyBrief.prompt(brief: nil, items: items, now: now, previewCharacters: preview),
                                           maxTokens: 8192)
                try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
                model = r.model
                return DailyBrief.merge(r.text, into: nil, items: items, now: now, model: r.model)
            }
            var level = digested, groups: [Int64: [Int64]] = [:], covered: [DailyBrief.Item] = []
            var firstPass = true
            while level.count > limit {
                var next: [DailyBrief.Item] = [], nextGroups: [Int64: [Int64]] = [:]
                var queue = DailyBrief.groups(level, size: limit)[...]
                while let chunk = queue.first {
                    queue = queue.dropFirst()
                    progress("Writing brief")
                    do {
                        if let partial = try await write(chunk) {
                            let n = DailyBrief.notes(from: partial, groups: groups, now: now)
                            next += n.items; nextGroups.merge(n.groups) { a, _ in a }
                            if firstPass { covered += chunk }
                        }
                        step += 1
                    } catch AIError.tooLong where chunk.count > 2 {
                        // Too much for one request: in two halves.
                        let half = chunk.count / 2
                        queue = [Array(chunk.prefix(half)), Array(chunk.dropFirst(half))] + queue
                    } catch AIError.refused {
                        step += 1   // the next update tries these again
                    }
                }
                firstPass = false
                guard !next.isEmpty else { briefError = "The brief couldn't be written from these articles. Try again, or another model in Settings › AI."; return }
                // Stories that don't shrink (a model giving one story per article) go in as they are.
                level = next.count < level.count ? next : Array(next.prefix(limit))
                groups = nextGroups
            }
            progress("Writing brief")
            guard let final = try await write(level) else {
                briefError = "The brief couldn't be read from the answer. Try again, or another model in Settings › AI."
                return
            }
            let merged = DailyBrief.expanded(final, groups: groups, covered: covered.isEmpty ? level : covered)
            _ = model
            try? store.saveBrief(merged)
            brief = merged
            briefPending = DailyBrief.pick(briefCandidates(now: now), brief: merged, now: now).count
            writeBriefEntry(merged, unread: selectedArticleID != todayBriefID || selectedArticleID == nil)
            #if DEBUG || LENTO_DEV
            if UserDefaults.standard.bool(forKey: "LentoBrief") {
                print(String(format: "PERF brief in passes: %d articles, %d requests, %.1f s (digests %.1f s)", all.count, step + 1,
                             Date().timeIntervalSince(started), digestSeconds)); fflush(stdout)
            }
            #endif
            _ = digestSeconds
        } catch {
            briefError = (error as? AIError)?.description ?? error.localizedDescription
        }
    }

    /// Each article's digest: a few sentences written once from its first paragraphs and kept, so
    /// the brief is written from what the articles say rather than their titles. Articles the model
    /// can't or won't digest go in with their first lines.
    func withDigests(_ items: [DailyBrief.Item], provider p: any AIProvider, small: Bool) async throws -> [DailyBrief.Item] {
        var have = store.briefDigests(items.map(\.id))
        let missing = items.filter { have[$0.id] == nil }
        let chars = small ? DailyBrief.smallDigestSourceCharacters : DailyBrief.digestSourceCharacters
        var size = small ? 3 : 8
        var queue = missing[...]
        while !queue.isEmpty {
            let group = Array(queue.prefix(size))
            let sources = group.compactMap { it -> DailyBrief.Source? in
                guard let a = store.article(it.id) else { return nil }
                let text = HTML.plainText(a.fullContent ?? a.content)
                return DailyBrief.Source(id: it.id, title: it.title, feed: it.feed, text: text.isEmpty ? it.preview : text)
            }
            do {
                let r = try await p.answer(.digests, system: DailyBrief.digestSystem,
                                           prompt: DailyBrief.digestPrompt(sources, characters: chars), maxTokens: 8192)
                try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
                let got = DailyBrief.parseDigests(r.text, known: Set(group.map(\.id)))
                try? store.saveBriefDigests(got, model: r.model)
                have.merge(got) { a, _ in a }
                queue = queue.dropFirst(group.count)
            } catch AIError.tooLong where size > 1 {
                size = max(1, size / 2)
            } catch AIError.refused {
                queue = queue.dropFirst(group.count)   // first lines will do for these
            } catch AIError.tooLong {
                queue = queue.dropFirst(group.count)
            }
        }
        return items.map { var it = $0; it.digest = have[it.id]; return it }
    }

    func aiProvider() throws -> any AIProvider {
        guard let c = prefs.aiConfig else { throw AIError.notConfigured }
        return try AIFactory.provider(c, key: AIKeychain.load(c.kind))
    }

    /// The text that will be sent for a summary (shown before first use).
    func summaryPayload(_ a: Article) -> String {
        AIPrompts.clip(HTML.plainText(a.fullContent ?? a.content))
    }

    func summarize(regenerate: Bool = false) async {
        guard let a = current, canSummarize else { return }
        summaryFolded.remove(a.id)
        if summary[a.id] != nil && !regenerate { return }
        // Asked before: show the saved Key points, free and instant.
        if !regenerate, let cached = store.aiCached(articleID: a.id, kind: "summary") {
            summary[a.id] = cached
            summaryModel[a.id] = store.aiCachedModel(articleID: a.id, kind: "summary")
            return
        }
        if !prefs.aiSummaryConsent { summaryConsentPending = a.id; return }
        guard !summarizing.contains(a.id) else { return }
        let used = store.aiUsage().requests
        guard prefs.aiLimit.allows(used: used) else { summaryError = AIError.usageLimitReached.description; return }
        summarizing.insert(a.id)
        summaryError = nil
        defer { summarizing.remove(a.id) }
        do {
            let provider = try aiProvider()
            let text = summaryPayload(a)
            let r = provider.config.kind.smallContext ? try await provider.summarizeInParts( title: a.title, text: text)
                                                       : try await provider.summarize(title: a.title, text: text)
            try? store.aiRecordUsage(input: r.inputTokens, output: r.outputTokens)
            try? store.aiStore(articleID: a.id, kind: "summary", model: r.model, result: r.text)
            summary[a.id] = r.text
            summaryModel[a.id] = r.model
        } catch let e as AIError {
            summaryError = e.description
        } catch {
            summaryError = error.localizedDescription
        }
    }

    // MARK: UI helpers

    func show(_ text: String, undo: Bool = false, getVoices: Bool = false) {
        let t = Toast(text: text, undo: undo, getVoices: getVoices)
        toast = t
        Task { try? await Task.sleep(for: .seconds(undo || getVoices ? 8 : 4)); if toast == t { toast = nil } }
    }

    func toggleReadingMode() {
        if readingMode { readingMode = false; return }
        if current == nil { move(0) }
        if current != nil { readingMode = true }
    }

    // MARK: Back and forward

    /// Where the reader is: the sidebar row, the article (or feed page) showing.
    struct Place: Equatable {
        var selection: SidebarSelection
        var article: Int64?
        var feedPage: Int64?
    }

    var place: Place {
        var feedPage: Int64?
        if case .feed(let id) = detail { feedPage = id }
        return Place(selection: selection, article: feedPage == nil ? current?.id : nil, feedPage: feedPage)
    }

    var history = NavHistory<Place>()
    /// Applying a place from the history: what changes then isn't a new step.
    @ObservationIgnored private var navigating = false
    @ObservationIgnored private var visitPending = false
    @ObservationIgnored private var leavingScroll: Double = 0

    /// Several changes from one click (a row, then its first article) make one step: the place is
    /// noted once things settle, with the scroll offset of the place being left.
    func scheduleVisit() {
        guard !navigating, !visitPending else { return }
        visitPending = true
        leavingScroll = ReaderScroller.shared.offset
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.visitPending = false
            guard !self.navigating else { return }
            self.history.visit(self.place, leavingScroll: self.leavingScroll)
        }
    }

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }

    func goBack() {
        dropGonePlaces()
        guard let e = history.goBack(leavingScroll: ReaderScroller.shared.offset) else { return }
        go(to: e)
    }

    func goForward() {
        dropGonePlaces()
        guard let e = history.goForward(leavingScroll: ReaderScroller.shared.offset) else { return }
        go(to: e)
    }

    /// Deleted articles and removed feeds or rows leave the history before a step.
    private func dropGonePlaces() {
        history.remove { p in
            if let id = p.article, store.article(id) == nil { return true }
            if let f = p.feedPage, feed(f) == nil { return true }
            switch p.selection {
            case .feed(let id): return feed(id) == nil
            case .collection(let id): return !collections.contains { $0.id == id }
            case .smart(let id): return !smartFeeds.contains { $0.id == id }
            default: return false
            }
        }
    }

    private func go(to e: NavHistory<Place>.Entry) {
        navigating = true
        defer { navigating = false }
        let p = e.place
        if selection != p.selection { selection = p.selection }
        if let f = p.feedPage {
            detail = .feed(f)
        } else if let id = p.article {
            guard let a = store.article(id) else { return }
            if articles.contains(where: { $0.id == id }) {
                if selectedArticleID == id { current = a; currentTags = store.tags(forArticle: id) } else { selectedArticleID = id }
            } else {
                current = a; currentTags = store.tags(forArticle: id)
            }
            detail = .article
            let y = e.scroll
            if y > 0 { ReaderScroller.shared.restore(y, for: id) }
        } else {
            selectedArticleID = nil; current = nil; detail = .article
        }
    }

    /// Back to the empty reader; the list stays where it is.
    func closeArticle() {
        readerFocused = false
        readingMode = false
        if selectedArticleID != nil { selectedArticleID = nil } else { current = nil }
        detail = .article
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let e = event
            let handled = MainActor.assumeIsolated { self?.handleKey(e) ?? false }
            return handled ? nil : event
        }
        // A click in the article gives it the keyboard (↑/↓ then scroll it). Selectable text takes the
        // click itself, so this watches the mouse rather than relying on a tap gesture.
        // The mouse's back and forward buttons.
        navMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            nonisolated(unsafe) let e = event
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, !self.modalOpen else { return false }
                if e.buttonNumber == 3 { self.goBack(); return true }
                if e.buttonNumber == 4 { self.goForward(); return true }
                return false
            }
            return handled ? nil : event
        }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            nonisolated(unsafe) let e = event
            MainActor.assumeIsolated {
                if let sv = ReaderScroller.shared.scrollView, sv.window === e.window,
                   sv.bounds.contains(sv.convert(e.locationInWindow, from: nil)) {
                    self?.readerFocused = true
                }
            }
            return event
        }
    }

    /// Articles missing from the search index (and pages downloaded before search read them) go in,
    /// in the background, a batch at a time.
    func fillSearchIndexLater() {
        let store = self.store
        Task.detached(priority: .utility) {
            let log = Logger(subsystem: "rocks.adro.lento", category: "search")
            var missing = 0, pages = 0
            let started = Date()
            while true {
                let r = store.fillSearchIndex()
                missing += r.missing; pages += r.pages
                if r.missing == 0 && r.pages == 0 { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            if missing + pages > 0 {
                log.notice("search index filled: \(missing, privacy: .public) articles added, \(pages, privacy: .public) downloaded pages read, \(Date().timeIntervalSince(started), privacy: .public) s")
            }
        }
    }

    /// ⌘F: find in the open article; with none open, search all articles.
    func findInArticle() {
        paletteOpen = false
        if current != nil, detail == .article, !searchOpen { ArticleFind.shared.open() } else { searchOpen = true }
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if e.keyCode == 53 { // Esc closes the frontmost window, sheet or panel, even from inside a text field.
            // A popover (icon picker, menus) closes itself.
            if let w = NSApp.keyWindow, String(describing: type(of: w)).contains("Popover") { return false }
            if confirmUnsubscribe != nil { confirmUnsubscribe = nil; return true }
            if priorityConsentOpen { priorityConsentOpen = false; return true }
            if summaryConsentPending != nil { summaryConsentPending = nil; return true }
            if changingAddress != nil { changingAddress = nil; return true }
            if feedSettingsFor != nil { feedSettingsFor = nil; return true }
            if smartEditor != nil { smartEditor = nil; return true }
            if tagSheetForArticle { tagSheetForArticle = false; return true }
            if addFeedOpen { addFeedOpen = false; return true }
            if resetOpen { resetOpen = false; return true }
            if collectionSheet != nil { collectionSheet = nil; return true }
            if ArticleFind.shared.isOpen, !searchOpen, !paletteOpen { ArticleFind.shared.close(); return true }
            if searchOpen {
                if !searchDraft.isEmpty { searchDraft = "" } else { searchOpen = false }
                return true
            }
            if paletteOpen { paletteOpen = false; return true }
            if settingsOpen { settingsOpen = false; return true }
            if readingMode { readingMode = false; return true }
            if readerFocused { readerFocused = false; return true }
            if searching { search = ""; return true }
            // From an article back to the feed's home page.
            if case .feed(let id) = selection, detail == .article, current != nil { openFeed(id); return true }
            // Otherwise Esc closes the article.
            if detail == .article, current != nil { closeArticle(); return true }
            return false
        }
        // Leave typing alone.
        // (Selectable article text is a non-editable text view: keys still belong to Lento there.)
        if let r = NSApp.keyWindow?.firstResponder, (r as? NSTextView)?.isEditable == true || r is NSTextField { return false }
        if NSApp.keyWindow?.attachedSheet != nil || settingsOpen || onboardingOpen || paletteOpen || searchOpen || collectionSheet != nil || addFeedOpen || smartEditor != nil || tagSheetForArticle { return false }
        // ⌘Z right after deleting articles or removing feeds puts them back.
        if mods == .command, e.charactersIgnoringModifiers == "z", !lastDeleted.isEmpty || !lastRemoved.isEmpty { undoLast(); return true }
        // Back and forward through where you've been, like a browser.
        if mods == .command, e.charactersIgnoringModifiers == "[" { goBack(); return true }
        if mods == .command, e.charactersIgnoringModifiers == "]" { goForward(); return true }
        // ⌥← / ⌥→ in a brief: the day before, the day after.
        if mods == .option, let a = current, isBrief(a), detail == .article {
            if e.keyCode == 123 { showAdjacentBrief(-1); return true }
            if e.keyCode == 124 { showAdjacentBrief(1); return true }
        }
        let inReader = (readerFocused || readingMode) && detail == .article && current != nil && !showingWeb
        // ⌫ in the list deletes the selected article.
        if !inReader, !readingMode, mods.isDisjoint(with: [.command, .control, .option]), e.keyCode == 51 || e.keyCode == 117,
           detail == .article, selectedArticleID != nil { deleteArticles(); return true }
        if inReader, mods.isDisjoint(with: [.command, .control]) {
            let shift = mods.contains(.shift), option = mods.contains(.option)
            switch e.keyCode {
            case 125: ReaderScroller.shared.scroll(option ? .bottom : .line(1)); return true    // ↓
            case 126: ReaderScroller.shared.scroll(option ? .top : .line(-1)); return true      // ↑
            case 121: ReaderScroller.shared.scroll(.page(1)); return true                       // page down
            case 116: ReaderScroller.shared.scroll(.page(-1)); return true                      // page up
            case 119: ReaderScroller.shared.scroll(.bottom); return true                        // end
            case 115: ReaderScroller.shared.scroll(.top); return true                           // home
            case 123: readerFocused = false; return true                                        // ← back to the list
            case 49:                                                                            // space
                if shift { ReaderScroller.shared.scroll(.page(-1)) }
                else if !ReaderScroller.shared.scroll(.page(1)) { nextUnread() }               // at the end: next unread
                return true
            default: break
            }
        }
        guard mods.isDisjoint(with: [.command, .control, .option]) else { return false }
        if e.keyCode == 125 { move(1); return true }   // ↓
        if e.keyCode == 126 { move(-1); return true }  // ↑
        if (e.keyCode == 124 || e.keyCode == 36), detail == .article, current != nil, !showingWeb { readerFocused = true; return true } // → or Return
        switch e.charactersIgnoringModifiers {
        case "j": move(1)
        case "k": move(-1)
        case " ": nextUnread()
        case "s": toggleStar()
        case "m": toggleRead()
        case "o": openInBrowser()
        case "w": toggleWebMode()
        case "t": if current != nil { tagSheetForArticle = true }
        default: return false
        }
        return true
    }
}

// MARK: - Starter feeds, onboarding and demo content

extension AppModel {
    /// Subscribe to picked starter feeds, filing each topic into a collection of the same name.
    func subscribeStarter(_ picked: Set<String>) async {
        var created: [String: Int64] = [:]
        for topic in StarterFeeds.topics {
            let feeds = topic.feeds.filter { picked.contains($0.url) }
            guard !feeds.isEmpty else { continue }
            let cid: Int64
            if let existing = collections.first(where: { $0.name == topic.name && !$0.isSystem }) { cid = existing.id }
            else if let id = try? store.createCollection(name: topic.name, icon: topic.icon, parentID: nil) { cid = id }
            else { cid = store.unsortedID }
            created[topic.name] = cid
            await withTaskGroup(of: (StarterFeed, DiscoveredFeed?).self) { group in
                for f in feeds {
                    group.addTask { [fetcher] in (f, try? await fetcher.discover(f.url)) }
                }
                for await (f, d) in group {
                    // Starter feeds keep their short, curated names ("Smashing Magazine", not the feed's tagline).
                    if let d { _ = subscribe(d, collectionID: cid, title: f.title, quiet: true) }
                }
            }
        }
        reloadSidebar(); reloadArticles()
    }

    /// Debug only (`-LentoDemo YES`): a realistic library for screenshots and design review.
    // MARK: Themes

    func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose Poiesis theme files to add to Lento."
        guard panel.runModal() == .OK else { return }
        var last: String?
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url), let theme = ThemeFile.decode(data) else { continue }
            try? data.write(to: AppPaths.themes.appendingPathComponent("\(theme.id).json"))
            last = theme.id
        }
        themes = ThemeFile.loadAll()
        if let last { prefs.colorTheme = last }
    }

    func linkPoiesisThemes() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = ThemeFile.poiesisThemesFolder
        panel.prompt = "Use This Folder"
        panel.message = "Lento reads Poiesis's themes folder (it never changes it). It is already selected: choose Use This Folder."
        guard panel.runModal() == .OK, let url = panel.url,
              let bm = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                             includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        UserDefaults.standard.set(bm, forKey: ThemeFile.poiesisBookmarkKey)
        poiesisThemesLinked = true
        themes = ThemeFile.loadAll()
    }

    func unlinkPoiesisThemes() {
        UserDefaults.standard.removeObject(forKey: ThemeFile.poiesisBookmarkKey)
        poiesisThemesLinked = false
        themes = ThemeFile.loadAll()
    }

    func loadDemoFeeds() async {
        // -LentoDemoFeeds url,url overrides the demo set (debugging how particular feeds render).
        let custom = UserDefaults.standard.string(forKey: "LentoDemoFeeds")?.split(separator: ",").map(String.init)
        let picks: [String] = custom.map { $0.map { String($0.split(separator: "=", maxSplits: 1).last!) } } ?? [
            "https://adro.rocks/feed.xml", "https://ravenshelf.com/@adro/feed",
            "https://daringfireball.net/feeds/main", "https://www.macstories.net/feed/", "https://sixcolors.com/feed/",
            "https://simonwillison.net/atom/everything/", "https://feeds.arstechnica.com/arstechnica/index",
            "https://www.smashingmagazine.com/feed/", "https://www.quantamagazine.org/feed/", "https://nautil.us/feed/",
            "https://www.themarginalian.org/feed/",
        ]
        await subscribeStarter(Set(picks))
        // Custom demo feeds outside the starter catalog: "Collection=url" puts one in a collection.
        if let custom {
            let known = Set(StarterFeeds.topics.flatMap { $0.feeds.map(\.url) })
            for entry in custom {
                let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
                let url = parts.last!, name = parts.count == 2 ? parts[0] : nil
                guard !known.contains(url), let d = try? await fetcher.discover(url) else { continue }
                var cid: Int64? = nil
                if let name {
                    cid = collections.first(where: { $0.name == name && !$0.isSystem })?.id
                        ?? (try? store.createCollection(name: name, icon: "folder", parentID: nil))
                    reloadSidebar()
                }
                _ = subscribe(d, collectionID: cid, quiet: true)
            }
        }
        if let df = feeds.first(where: { $0.url.contains("daringfireball") }) { try? store.setTags(forFeed: df.id, names: ["apple"]) }
        if let sm = feeds.first(where: { $0.url.contains("smashing") }) { try? store.setTags(forFeed: sm.id, names: ["design"]) }
        if let q = feeds.first(where: { $0.url.contains("quanta") }) { try? store.setTags(forFeed: q.id, names: ["longread"]) }
        reloadSidebar()
    }

    func finishOnboarding() {
        prefs.hasOnboarded = true
        onboardingOpen = false
        selection = .window(.today)
        Task { await refreshAll() }
    }
}

/// Launch arguments used for screenshots and debugging. UserDefaults parses `-Key value` pairs.
enum Launch {
    static var d: UserDefaults { .standard }
    static var appearance: Appearance? { d.string(forKey: "LentoAppearance").flatMap(Appearance.init(rawValue:)) }
    static var demo: Bool { d.bool(forKey: "LentoDemo") }
    static var skipOnboarding: Bool { d.bool(forKey: "LentoSkipOnboarding") }
    static var screen: String? { d.string(forKey: "LentoScreen") }
    static var library: String? { d.string(forKey: "LentoLibrary") }
    /// Screenshots: open the Add Feed sheet in a given state.
    static var addFeedState: String? { d.string(forKey: "LentoAddFeed") }
    static func string(_ key: String) -> String? { d.string(forKey: key) }
    /// Tests and screenshots: use a local Ollama model for AI, consent given, never saved.
    static var ollamaModel: String? { d.string(forKey: "LentoAIOllama") }
}

@MainActor @Observable
final class FeedActivity {
    var loading = false
}


/// Shows notifications while Lento is in front, and opens what a clicked one is about.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationRouter()
    @MainActor weak var model: AppModel?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let box = UnsafeSendable(info)
        DispatchQueue.main.async { MainActor.assumeIsolated { self.model?.openFromNotification(box.value) } }
        done()
    }
}

private struct UnsafeSendable<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
