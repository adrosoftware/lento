// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// Sidebar · list · page, like Poiesis's three-pane frame.
struct RootView: View {
    @Environment(AppModel.self) var model

    var unsubscribeShown: Binding<Bool> {
        Binding(get: { model.confirmUnsubscribe != nil }, set: { if !$0 { model.confirmUnsubscribe = nil } })
    }
    var unsubscribeTitle: String {
        "Unsubscribe from " + (model.confirmUnsubscribe.flatMap { model.feed($0)?.displayTitle } ?? "this feed") + "?"
    }
    var unsubscribeMessage: String {
        guard let id = model.confirmUnsubscribe else { return "" }
        let n = model.store.articleCount(feedID: id)
        let starred = n.starred > 0 ? ", \(n.starred) of them starred," : ""
        return "Its \(n.all) article\(n.all == 1 ? "" : "s")\(starred) go with it. You can undo right after."
    }

    var body: some View {
        @Bindable var model = model
        let t = model.theme
        ZStack {
            Group {
            if model.readingMode, let a = model.current {
                ReaderView(article: a).transition(.opacity)
            } else {
                GeometryReader { geo in
                let L = PaneLayout(width: geo.size.width, scale: model.prefs.uiScale)
                let hidden = !model.sidebarShown
                HStack(spacing: 0) {
                    // Hidden, the sidebar keeps its views (rebuilding hundreds of rows was the slow part).
                    // Its width is fixed for the window size, so a narrow window never squeezes it.
                    SidebarView().frame(width: L.sidebar - L.inset)
                        .padding([.top, .leading, .bottom], L.inset)
                        .frame(width: hidden ? 0 : L.sidebar, alignment: .trailing)
                        .clipped()
                        .opacity(hidden ? 0 : 1)
                        .allowsHitTesting(!hidden)
                        .accessibilityHidden(hidden)
                    if model.selection == .tidy {
                        TidyView().frame(minWidth: Tok.Size.pageMin, maxWidth: .infinity, maxHeight: .infinity)
                    } else if model.selection == .broken {
                        BrokenFeedsView().frame(minWidth: Tok.Size.pageMin, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ArticleListView().frame(width: L.pane)
                        Rectangle().fill(t.p.border).frame(width: 1).ignoresSafeArea()
                        VStack(spacing: 0) {
                            ReaderBar()
                            detail
                        }
                        .frame(minWidth: PaneLayout.readerMin, maxWidth: .infinity)
                    }
                }
                .onChange(of: L.narrow, initial: true) { _, n in if model.narrowWindow != n { model.narrowWindow = n } }
                }
            }
            }
            // Behind a modal (search, palette, sheets) the window is softly blurred and takes no
            // clicks, scrolls or hovers until it closes.
            .blur(radius: model.modalOpen ? 6 : 0)
            .allowsHitTesting(!model.modalOpen)
            .accessibilityHidden(model.modalOpen)

            if model.paletteOpen {
                Color.black.opacity(t.dark ? 0.4 : 0.16).ignoresSafeArea()
                    .onTapGesture { model.paletteOpen = false }
                    .transition(.opacity)
                VStack { PaletteView().padding(.top, t.s(96)); Spacer() }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            if model.searchOpen {
                Color.black.opacity(t.dark ? 0.4 : 0.16).ignoresSafeArea()
                    .onTapGesture { model.searchOpen = false }
                    .transition(.opacity)
                VStack { SearchModal().padding(.top, t.s(96)); Spacer() }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            if model.addFeedOpen {
                AddFeedSheet().transition(.opacity)
            }
            if let id = model.changingAddress {
                ChangeAddressSheet(feedID: id).transition(.opacity)
            }

            if model.onboardingOpen {
                OnboardingView().transition(.opacity)
            }

            // Above onboarding, which opens it at AI ("Set Up…").
            if model.settingsOpen {
                SettingsModal().transition(.opacity)
            }

            if let id = model.feedSettingsFor {
                FeedSettingsSheet(feedID: id).transition(.opacity)
            }

            if let mode = model.collectionSheet {
                CollectionSheet(mode: mode).transition(.opacity)
            }

            if model.resetOpen {
                ResetSheet().transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                HStack(spacing: Tok.Space.s3) {
                    Text(toast.text).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text)
                    if toast.undo {
                        Button("Undo") { model.undoLast() }.buttonStyle(.plain)
                            .font(t.font(Tok.Typo.control, .semibold)).foregroundStyle(t.p.accent)
                    }
                    if toast.getVoices {
                        Button("Get Voices") { Voices.openVoiceSettings(); model.toast = nil }.buttonStyle(.plain)
                            .font(t.font(Tok.Typo.control, .semibold)).foregroundStyle(t.p.accent)
                    }
                    Button { model.toast = nil } label: {
                        Image(systemName: "xmark").font(.system(size: t.s(10), weight: .semibold)).foregroundStyle(t.p.textFaint)
                            .frame(width: t.s(16), height: t.s(16)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Dismiss")
                }
                .padding(.horizontal, t.s(14)).padding(.vertical, t.s(9))
                .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                .elevation(.pop, t)
                .padding(.bottom, Tok.Space.s5)
                .transition(.opacity)
            }
        }
        .animation(Tok.Motion.out(Tok.Motion.base), value: model.readingMode)
        // No animation on the sidebar: animating it relaid the list and the article on every frame.
        .animation(Tok.Motion.out(Tok.Motion.base), value: model.paletteOpen)
        .animation(Tok.Motion.out(Tok.Motion.base), value: model.searchOpen)
        .animation(Tok.Motion.out(Tok.Motion.quick), value: model.collectionSheet)
        .animation(Tok.Motion.out(Tok.Motion.quick), value: model.settingsOpen)
        .animation(Tok.Motion.out(Tok.Motion.quick), value: model.addFeedOpen)
        .animation(Tok.Motion.out(Tok.Motion.calm), value: model.onboardingOpen)
        .animation(Tok.Motion.out(Tok.Motion.base), value: model.toast)
        .background(t.p.bg)
        .background(TrafficLightAligner(barHeight: t.s(Tok.Size.titlebar)))
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.theme, t)
        .onAppear { model.applyAppearance() }
        .sheet(item: $model.smartEditor) { f in SmartFeedEditor(feed: f).environment(\.theme, t) }
        .sheet(isPresented: $model.aboutOpen) { AboutView().environment(\.theme, t) }
        .alert(unsubscribeTitle, isPresented: unsubscribeShown) {
            Button("Unsubscribe", role: .destructive) {
                if let id = model.confirmUnsubscribe { model.unsubscribe([id]) }
                model.confirmUnsubscribe = nil
            }
            Button("Cancel", role: .cancel) { model.confirmUnsubscribe = nil }
        } message: {
            Text(unsubscribeMessage)
        }
        .alert("Sort by Priority?", isPresented: $model.priorityConsentOpen) {
            Button("Turn On") { model.acceptPriorityConsent() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To rank your unread articles, Lento sends their titles and feed names, the feeds you open most and how often, and the titles you read lately to \(model.prefs.aiConfig.map { "\($0.kind.label) (\($0.model))" } ?? "your AI provider"). Article text is not sent. Newest first stays one click away.")
        }
        .dropDestination(for: URL.self) { urls, _ in
            var handled = false
            for u in urls {
                if u.isFileURL, ["opml", "xml"].contains(u.pathExtension.lowercased()) { model.importOPML(from: u); handled = true }
                else if !u.isFileURL { model.addFeedInput = u.absoluteString; model.addFeedOpen = true; handled = true }
            }
            return handled
        }
        .frame(minWidth: PaneLayout.windowMin.width, minHeight: PaneLayout.windowMin.height)
        .onAppear {
            ScreenshotSupport.apply(model)
            if let s = Launch.screen, s.hasPrefix("settings") {
                model.settingsCategory = SettingsCategory(rawValue: String(s.dropFirst("settings-".count))) ?? .general
                model.settingsOpen = true
            }
        }
    }

    @ViewBuilder var detail: some View {
        let t = model.theme
        switch model.detail {
        case .feed(let id): FeedPageView(feedID: id)
        case .article:
            if let a = model.current, model.isBrief(a) {
                // Lento's own entry: today's brief (with its bar), or a past day's.
                VStack(spacing: 0) {
                    let today = a.id == model.todayBriefID
                    BriefDayBar()
                    if today && a.content.isEmpty {
                        BriefStart()
                    } else {
                        if today { BriefBar() }
                        ArticleView(article: a)
                    }
                }
                .environment(\.openURL, OpenURLAction { url in model.openLentoURL(url) ? .handled : .systemAction })
            } else if let a = model.current {
                ArticleView(article: a)
            } else if model.feeds.isEmpty {
                // The list already explains what to do; keep the reader quiet.
                t.p.bg
            } else {
                VStack(spacing: Tok.Space.s3) {
                    Spacer()
                    LogoMark().frame(width: t.s(64), height: t.s(54)).foregroundStyle(t.p.borderStrong.opacity(0.7))
                    Text("j / k to move · ⌘. to read · ⌘P for everything")
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).padding(.top, Tok.Space.s3)
                    Spacer()
                    let n = model.articles.count
                    Text("\(n) article\(n == 1 ? "" : "s")").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                        .monospacedDigit().padding(.bottom, Tok.Space.s5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(t.p.bg)
            }
        }
    }
}

/// About: the icon, the name, the version, one line.
struct AboutView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        VStack(spacing: Tok.Space.s2) {
            AppIconImage(size: 96)
            Text(AppPaths.appName).font(t.serif(26, .bold)).foregroundStyle(t.p.text).padding(.top, Tok.Space.s2)
            Text("Version \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).monospacedDigit()
            Text("A calm RSS reader. Local, private, yours.")
                .font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textMuted).padding(.top, Tok.Space.s2)
            Text("© 2026 Adro Morelos · Mozilla Public License 2.0")
                .font(t.font(Tok.Typo.tiny)).foregroundStyle(t.p.textFaint).padding(.top, Tok.Space.s3)
            PillButton(title: "Close", quiet: true) { model.aboutOpen = false }.padding(.top, Tok.Space.s4)
        }
        .padding(Tok.Space.s6)
        .frame(width: 340)
        .background(t.p.bg)
    }
}

extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    var buildNumber: String { object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}

/// Launch-argument hooks so every screen can be captured without clicking (debug and design review).
@MainActor
enum ScreenshotSupport {
    static func apply(_ model: AppModel) {
        if let size = UserDefaults.standard.string(forKey: "LentoWindow")?.split(separator: "x").compactMap({ Double($0) }),
           size.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                w.setFrame(NSRect(x: 80, y: 80, width: size[0], height: size[1]), display: true)
            }
        }
        if Launch.addFeedState != nil { model.addFeedOpen = true }
        // Screenshots: every feed row in its "refreshing" state.
        #if DEBUG || LENTO_DEV
        if PerfProbe.enabled { Task { await PerfProbe.run(model) } }
        if UserDefaults.standard.bool(forKey: "LentoStress") { Task { await PerfProbe.stress(model) } }
        if UserDefaults.standard.bool(forKey: "LentoStressListen") { Task { await PerfProbe.stressListen(model) } }
        if UserDefaults.standard.bool(forKey: "LentoImageAudit") { Task { await PerfProbe.imageAudit(model) } }
        if UserDefaults.standard.bool(forKey: "LentoAIProbe") { Task { await PerfProbe.aiProbe(model) } }
        if UserDefaults.standard.bool(forKey: "LentoAIEndToEnd") { Task { await PerfProbe.aiEndToEnd(model) } }
        #endif
        if UserDefaults.standard.bool(forKey: "LentoShowLoading") {
            Task { try? await Task.sleep(for: .seconds(2)); model.feeds.forEach { model.activity($0.id).loading = true } }
        }
        // -LentoSearch <text>: start with a global search (screenshots).
        if let q = UserDefaults.standard.string(forKey: "LentoSearch") { model.search = q }
        // -LentoImages YES|NO overrides the image preference (screenshots).
        if UserDefaults.standard.object(forKey: "LentoImages") != nil {
            model.prefs.showImages = UserDefaults.standard.bool(forKey: "LentoImages")
        }
        guard let screen = Launch.screen else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if screen.hasPrefix("onboarding-") { OnboardingView.startStep = Int(screen.dropFirst("onboarding-".count)) ?? 0 }
            // Re-create the onboarding view so it opens on the requested step.
            model.onboardingOpen = false
            if screen.hasPrefix("onboarding") { DispatchQueue.main.async { model.onboardingOpen = true } }
            switch screen {
            case "reader", "article", "reading", "web":
                // -LentoArticleFeed <part of a feed URL> and -LentoArticleIndex n pick a particular article.
                let d = UserDefaults.standard
                if let part = d.string(forKey: "LentoArticleFeed"), let f = model.feeds.first(where: { $0.url.contains(part) }) {
                    model.selection = .feed(f.id)
                } else {
                    model.selection = .window(.year)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let i = d.object(forKey: "LentoArticleIndex") != nil ? d.integer(forKey: "LentoArticleIndex") : 1
                    if let title = d.string(forKey: "LentoArticleTitle"), let a = model.articles.first(where: { $0.title.contains(title) }) {
                        model.selectedArticleID = a.id
                    } else {
                        model.selectedArticleID = model.articles.dropFirst(i).first?.id ?? model.articles.first?.id
                    }
                    if screen == "reading" { model.readingMode = true }
                    // -LentoDelete YES: delete the picked article, to show the toast and Recently Deleted.
                    if d.bool(forKey: "LentoDelete") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { model.deleteArticles() }
                    }
                    // -LentoListenPart n: mark the paragraph Listen reads as its nth part (0 is the
                    // title), as if reading aloud, without any sound.
                    if d.object(forKey: "LentoListenPart") != nil {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            guard let a = model.current, let blocks = model.readyBlocks(for: a) else { return }
                            let parts = SpeechScript.parts(title: a.title, blocks: blocks)
                            let n = min(d.integer(forKey: "LentoListenPart"), parts.count - 1)
                            model.listeningID = a.id
                            model.listeningBlock = parts[n].block
                            print("LISTEN part \(n): \(parts[n].text.prefix(80))")
                        }
                    }
                    if d.bool(forKey: "LentoKeyPoints") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Task { await model.summarize() } }
                    }
                }
            case "feed", "feedsettings":
                let want = Launch.string("LentoFeed") ?? "daringfireball"
                if let f = model.feeds.first(where: { $0.url.contains(want) }) ?? model.feeds.first {
                    model.selection = .feed(f.id); model.detail = .feed(f.id)
                    if screen == "feedsettings" { model.feedSettingsFor = f.id }
                }
            case "brief":
                // -LentoScreen brief: Today so far, today's brief open (-LentoBriefDay previous: the day
                // before, then -LentoBriefBack YES goes back with ⌘[).
                model.selection = .brief
                if Launch.string("LentoBriefDay") == "previous" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { model.showAdjacentBrief(-1) }
                    if UserDefaults.standard.bool(forKey: "LentoBriefBack") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { model.goBack() }
                    }
                }
            case "calendar":
                model.selection = .calendar
                if let d = Launch.string("LentoDay").flatMap({ DayParser.parse($0) }) { model.goToDay(d) }
                if let first = model.articles.dropFirst().first { model.selectedArticleID = first.id }
            case "reset":
                model.resetOpen = true
            case "address":
                if let f = model.feeds.first(where: { $0.url.contains("ravenshelf") }) ?? model.feeds.first {
                    model.selection = .feed(f.id); model.detail = .feed(f.id)
                    model.changeAddressInput = "ravenshelf.com"; model.changingAddress = f.id
                }
            case "tidy": model.selection = .tidy
            case "broken": model.selection = .broken
            case "palette": model.paletteOpen = true
            case "newcollection": model.newCollection()
            case "editcollection":
                if let c = model.collections.first(where: { !$0.isSystem }) { model.collectionSheet = .edit(c.id) }
            case "search":
                if let q = Launch.string("LentoSearch") { model.rememberSearch(q) }
                model.searchOpen = true
            case "smart" where Launch.string("LentoDescribe") != nil:
                model.smartEditor = SmartFeed(id: 0, name: "", icon: SidebarIcons.smart, rule: SmartRule(), notify: false)
            case "smart":
                model.smartEditor = SmartFeed(id: 0, name: "Long reads about Apple", icon: SidebarIcons.smart,
                                              rule: .search("Apple"), notify: false)
            case "smart-words":
                // Whole words, match case and a negation, for the docs.
                model.smartEditor = SmartFeed(id: 0, name: "AI, not Airbnb", icon: SidebarIcons.smart, rule: SmartRule(root: SmartGroup(items: [
                    .condition(SmartCondition(field: .anyText, op: .containsWord, text: "AI, machine learning", matchCase: true)),
                    .condition(SmartCondition(field: .title, op: .notContainsWord, text: "Airbnb")),
                    .group(SmartGroup(match: .any, items: [
                        .condition(SmartCondition(field: .link, op: .matches, text: #"\.(dev|ai)/"#)),
                        .condition(SmartCondition(field: .published, op: .inLastDays, number: 30)),
                    ])),
                ])), notify: false)
            case "about": model.aboutOpen = true
            case "empty": model.selection = .window(.today)
            default: break
            }
            if let out = UserDefaults.standard.string(forKey: "LentoSnapshot") {
                let delay = UserDefaults.standard.double(forKey: "LentoSnapshotDelay")
                DispatchQueue.main.asyncAfter(deadline: .now() + (delay > 0 ? delay : 4)) {
                    snapshot(to: out, settings: false)
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// Draw a window (frame view included, so the traffic lights show) into a PNG at 2×.
    /// Works while the screen is locked, unlike screencapture.
    static func snapshot(to path: String, settings: Bool) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.frame.width > 300 }
        let pick = settings ? windows.min { $0.frame.width < $1.frame.width } : windows.max { $0.frame.width < $1.frame.width }
        guard let w = pick, let view = w.contentView?.superview ?? w.contentView else { return }
        let rect = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        // Draw an attached sheet (smart feed editor, add feed) over the window, where it sits on screen.
        if let sheet = w.attachedSheet, let sv = sheet.contentView?.superview ?? sheet.contentView,
           let srep = sv.bitmapImageRepForCachingDisplay(in: sv.bounds) {
            sv.cacheDisplay(in: sv.bounds, to: srep)
            let img = NSImage(size: rect.size)
            img.addRepresentation(rep)
            let out = NSImage(size: rect.size, flipped: false) { r in
                img.draw(in: r)
                let f = sheet.frame, wf = w.frame
                let origin = NSPoint(x: f.minX - wf.minX, y: f.minY - wf.minY)
                let s = NSImage(size: f.size); s.addRepresentation(srep)
                s.draw(in: NSRect(origin: origin, size: f.size))
                return true
            }
            if let tiff = out.tiffRepresentation, let b = NSBitmapImageRep(data: tiff) {
                b.size = rect.size
                let px = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh,
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                px.size = rect.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: px)
                out.draw(in: NSRect(origin: .zero, size: rect.size))
                NSGraphicsContext.restoreGraphicsState()
                try? px.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                return
            }
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}


/// Pane widths for a window width: the sidebar and list give a little in smaller windows, the reader
/// keeps a readable minimum, and below that the sidebar steps aside instead of being squeezed.
struct PaneLayout: Equatable {
    static let readerMin: CGFloat = 380
    static let windowMin = CGSize(width: 700, height: 520)
    let sidebar: CGFloat, pane: CGFloat, inset: CGFloat, narrow: Bool

    init(width w: CGFloat, scale s: Double) {
        let s = CGFloat(s)
        inset = 8
        sidebar = min(max(w * 0.19, 208 * s), 240 * s)
        pane = min(max(w * 0.27, 280 * s), 320 * s)
        narrow = w < sidebar + pane + 1 + Self.readerMin
    }
}
