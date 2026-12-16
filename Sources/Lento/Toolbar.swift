// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AppKit
import ReaderCore

/// The top strips of the three panes, all on the traffic lights' line (see TrafficLightAligner).
/// Everything here is also in the menus and the command palette.



/// The sidebar's strip on the traffic lights' line: kept empty, so the window buttons sit alone and
/// the logo row follows below the title bar.
struct SidebarBar: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    var body: some View {
        HStack(spacing: t.s(2)) {
            Spacer(minLength: 0)
            ToolIcon(symbol: "sidebar.left", help: "Hide Sidebar (⌃⌘S)", onSide: true) { model.toggleSidebar() }
            if model.refreshing {
                ProgressView().controlSize(.small).scaleEffect(0.75)
                    .frame(width: t.s(28), height: t.s(28)).help("Refreshing…")
            } else {
                ToolIcon(symbol: "arrow.clockwise", help: "Refresh All (⌘R)", onSide: true) { Task { await model.refreshAll() } }
            }
        }
        // The panel starts 8pt below the window top: this keeps the icons on the traffic lights' line.
        .frame(height: t.s(Tok.Size.titlebar) - t.s(16))
    }
}

extension View {
    /// The pointing hand over anything that works like a link (opens a page, a feed, a site).
    func linkCursor() -> some View { pointerStyle(.link) }
}



/// The list's title row on the traffic lights' line: the view's title, feed info and the view menu.
struct ListBar: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        HStack(spacing: Tok.Space.s2) {
            if !model.sidebarShown {
                Color.clear.frame(width: 62)     // the window buttons
                PlainIconButton(symbol: "sidebar.left", help: "Show Sidebar (⌃⌘S)") { model.toggleSidebar() }
            }
            Group {
                if case .feed(let id) = model.selection, !model.searching {
                    Button { model.openFeed(id) } label: { title }.buttonStyle(.plain).help("Feed home page").linkCursor()
                } else { title }
            }
            Spacer(minLength: 0)
            if case .feed(let id) = model.selection, !model.searching {
                PlainIconButton(symbol: "info.circle", help: "Feed info (Esc)") { model.openFeed(id) }
            }
            if model.selection != .calendar, model.currentSource != nil, !model.searching {
                PlainIconButton(symbol: "calendar", help: model.calendarOn ? "Hide Calendar" : "Show by Day", active: model.calendarOn) {
                    model.calendarOn.toggle()
                }
            }
            FilterPill()
        }
        .padding(.horizontal, t.s(14))
        .frame(height: t.s(Tok.Size.titlebar))
    }

    var title: some View {
        Text(model.searching ? "Search" : model.selectionTitle).font(t.font(Tok.Typo.paneTitle, .bold))
            .tracking(-0.01 * t.s(Tok.Typo.paneTitle)).foregroundStyle(t.p.text).lineLimit(1)
    }
}

/// The view menu (⋯): unread only, sort, previews and thumbnails.
struct FilterPill: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    var body: some View {
        @Bindable var model = model
        Menu {
            Toggle("Unread Only", isOn: $model.prefs.unreadOnly)
            Toggle("Show Previews", isOn: $model.prefs.showPreviews)
            Toggle("Show Thumbnails", isOn: $model.prefs.showThumbnails)
            Picker("Sort", selection: $model.sortChoice) {
                Text("Newest First").tag(AppModel.SortChoice.newest)
                Text("Oldest First").tag(AppModel.SortChoice.oldest)
                if model.canPrioritize { Label("Priority", systemImage: "sparkle").tag(AppModel.SortChoice.priority) }
            }
            Divider()
            Button("Mark All as Read") { model.markAllRead() }
            if case .smart(let id) = model.selection, let f = model.smartFeeds.first(where: { $0.id == id }) {
                Button("Edit Smart Feed…") { model.smartEditor = f }
            }
        } label: {
            Image(systemName: "ellipsis").font(t.icon(Tok.Icon.toolbar)).foregroundStyle(t.p.textFaint)
                .frame(width: t.s(Tok.Size.smallButton), height: t.s(Tok.Size.smallButton))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("View options")
    }
}

/// `.ps-pagebar` on the traffic lights' line: quiet, right-aligned. The labelled Reader | Web
/// switch, the star when starred, the ⋯ menu and reading mode. Everything else is in the menus,
/// the palette and on keys.
struct ReaderBar: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        let a = model.detail == .article ? model.current : nil
        HStack(spacing: Tok.Space.s1) {
            // Back and forward through where you've been (⌘[ / ⌘]), and closing the article (Esc).
            ToolIcon(symbol: "chevron.left", help: "Back (⌘[)") { model.goBack() }
                .opacity(model.canGoBack ? 1 : 0.35).disabled(!model.canGoBack)
            ToolIcon(symbol: "chevron.right", help: "Forward (⌘])") { model.goForward() }
                .opacity(model.canGoForward ? 1 : 0.35).disabled(!model.canGoForward)
            if model.current != nil, model.detail == .article {
                ToolIcon(symbol: "xmark", help: "Close Article (Esc)") { model.closeArticle() }
            }
            Spacer(minLength: Tok.Space.s4)
            if let a {
                // One evenly spaced row: view switch | marks | sharing | more.
                if a.originalURL != nil {
                    ModeToggle(web: model.showingWeb) { model.toggleWebMode() }
                        .help("Reader or the original web page, remembered for this feed (⌘⇧W)")
                    BarDivider()
                }
                ToolIcon(symbol: a.starred ? "star.fill" : "star", help: a.starred ? "Unstar (⇧⌘S)" : "Star (⇧⌘S)", on: a.starred) { model.toggleStar() }
                ToolIcon(symbol: a.read ? "circle" : "circle.inset.filled", help: a.read ? "Mark as Unread (⇧⌘U)" : "Mark as Read (⇧⌘U)", on: !a.read) { model.toggleRead() }
                let listening = model.listeningID == a.id
                ToolIcon(symbol: listening && !model.listeningPaused ? "pause.fill" : "headphones",
                         help: listening ? (model.listeningPaused ? "Resume Listening (⇧⌘L)" : "Pause Listening (⇧⌘L)") : "Listen (⇧⌘L)",
                         on: listening) { model.toggleListen() }
                if listening { ListenMenu() }
                BarDivider()
                if let u = a.originalURL {
                    ShareLink(item: u) { ToolGlyph(symbol: "square.and.arrow.up") }.buttonStyle(.plain).help("Share")
                }
                if model.canSummarize {
                    // The one AI control in the reader: grey like the others, accent while it works.
                    ToolIcon(symbol: "sparkle", help: "Key Points (⇧⌘K)", on: model.summarizing.contains(a.id)) {
                        Task { await model.summarize() }
                    }
                }
                ToolIcon(symbol: "arrow.up.right.square", help: "Open Original (⌘O)") { model.openInBrowser() }
                    .opacity(a.originalURL == nil ? 0.35 : 1).disabled(a.originalURL == nil).linkCursor()
                BarDivider()
                ArticleMoreMenu(article: a)
            } else if case .feed(let id) = model.detail, let f = model.feed(id) {
                // A feed's page: back to the article, and the feed's menu, on the bar's line.
                if model.current != nil {
                    ToolIcon(symbol: "chevron.left", help: "Back to the article") { model.detail = .article }
                    BarDivider()
                }
                FeedMoreMenu(feed: f)
            }
            if a != nil || model.detail != .article { BarDivider() }
            SearchButton()
        }
        .padding(.horizontal, t.s(14))
        .frame(height: t.s(Tok.Size.titlebar))
    }
}

/// A short hairline between groups of toolbar buttons.
struct BarDivider: View {
    @Environment(\.theme) var t
    var body: some View {
        Rectangle().fill(t.p.hairline).frame(width: 1, height: t.s(16)).padding(.horizontal, t.s(6))
    }
}

struct FeedMoreMenu: View {
    @Environment(AppModel.self) var model
    let feed: Feed
    var body: some View {
        Menu {
            Button("Refresh") { Task { await model.refresh(feedID: feed.id) } }
            Button("Mark All as Read") { model.markAllRead(feedID: feed.id) }
            Divider()
            Button("Change Feed Address…") { model.changingAddress = feed.id }
            Button("Copy Feed Address") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(feed.url, forType: .string)
                model.show("Feed address copied.")
            }
            Divider()
            Button("Feed Settings…") { model.feedSettingsFor = feed.id }
            Button("Unsubscribe…", role: .destructive) { model.confirmUnsubscribe = feed.id }
        } label: { ToolGlyph(symbol: "ellipsis") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Feed actions")
    }
}

struct ArticleMoreMenu: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    var body: some View {
        Menu {
            Button(article.starred ? "Unstar" : "Star") { model.toggleStar() }
            Button("Tags…") { model.tagSheetForArticle = true }
            Button(article.read ? "Mark as Unread" : "Mark as Read") { model.toggleRead() }
            Divider()
            Picker("Article Text for This Feed", selection: Binding(get: { model.textMode(article.feedID) },
                                                                    set: { model.setTextMode($0, feedID: article.feedID) })) {
                Text("Automatic").tag(AppModel.TextMode.automatic)
                Text("Feed Text Only").tag(AppModel.TextMode.feed)
                Text("Always Full Article").tag(AppModel.TextMode.full)
            }
            Divider()
            Button("Open Original") { model.openInBrowser() }
            if let u = article.originalURL { ShareLink("Share…", item: u) }
            Button("Open Feed Page") { model.openFeed(article.feedID) }
            Button("Reading Mode") { model.toggleReadingMode() }
            if model.canSummarize {
                Divider()
                Button("Key Points") { Task { await model.summarize() } }
            }
        } label: {
            ToolGlyph(symbol: "ellipsis")
                .frame(width: t.s(Tok.Size.smallButton), height: t.s(Tok.Size.smallButton))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Article actions")
    }
}

/// Search terms highlighted in a line of the list.
func highlighted(_ s: String, terms: [String], tint: Color) -> AttributedString {
    var a = AttributedString(s)
    for term in terms where term.count >= 2 {
        var start = a.startIndex
        while start < a.endIndex, let r = a[start...].range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
            a[r].backgroundColor = tint
            start = r.upperBound
        }
    }
    return a
}

/// A plain toolbar symbol: grey, borderless, a soft square on hover, the accent only when on.
struct ToolIcon: View {
    let symbol: String
    let help: String
    var on = false
    var onSide = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { ToolGlyph(symbol: symbol, on: on, onSide: onSide) }
            .buttonStyle(.plain).help(help)
    }
}

struct ToolGlyph: View {
    @Environment(\.theme) var t
    let symbol: String
    var on = false
    var onSide = false
    @State var hover = false

    var body: some View {
        Image(systemName: symbol).font(.system(size: t.s(14), weight: .regular)).imageScale(.medium)
            .foregroundStyle(on ? t.p.accent : hover ? (onSide ? t.side.strong : t.p.text) : (onSide ? t.side.muted : t.p.textMuted))
            .frame(width: t.s(28), height: t.s(28))
            .background(hover ? (onSide ? t.side.hover : t.p.text.opacity(0.07)) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .animation(Tok.Motion.out(Tok.Motion.quick), value: hover)
    }
}

/// While Listen reads: change the voice or the speed on the spot.
struct ListenMenu: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        @Bindable var model = model
        let lang = Listener.shared.language ?? Voices.base(Locale.preferredLanguages.first ?? "en")
        Menu {
            Picker("Voice", selection: Binding(get: { model.prefs.listenVoices[lang] ?? "" },
                                               set: { model.prefs.listenVoices[lang] = $0.isEmpty ? nil : $0 })) {
                Text("Best Available").tag("")
                if lang == Voices.systemLanguage { Text("System Voice (Siri or your Mac's choice)").tag(Voices.systemID) }
                ForEach(Voices.grouped(lang), id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.voices, id: \.identifier) { v in
                            Text([v.name, Voices.regionName(v)].compactMap { $0 }.joined(separator: " · ")).tag(v.identifier)
                        }
                    }
                }
            }
            .pickerStyle(.inline)
            Divider()
            Picker("Speed", selection: Binding(get: { Self.nearest(model.prefs.listenRate) },
                                               set: { model.prefs.listenRate = $0 })) {
                ForEach(Self.speeds, id: \.rate) { Text($0.label).tag($0.rate) }
            }
            Divider()
            if !Voices.hasPremium(lang) { Button("Get Premium Voices…") { Voices.openVoiceSettings() } }
            Button("Listen Settings…") { model.settingsCategory = .reading; model.settingsOpen = true }
        } label: {
            ToolGlyph(symbol: "waveform")
                .frame(width: t.s(Tok.Size.smallButton), height: t.s(Tok.Size.smallButton))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Voice and speed")
    }

    static let speeds: [(label: String, rate: Double)] = [
        ("Slower", 0.42), ("Relaxed", 0.46), ("Normal", 0.5), ("Brisk", 0.54), ("Faster", 0.58),
    ]
    static func nearest(_ r: Double) -> Double {
        speeds.min { abs($0.rate - r) < abs($1.rate - r) }?.rate ?? 0.5
    }
}
