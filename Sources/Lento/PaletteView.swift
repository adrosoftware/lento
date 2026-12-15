// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// ⌘P command palette: actions plus jump-to for feeds, collections, tags and smart feeds.
struct PaletteView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var query = ""
    @State var index = 0
    @FocusState var focused: Bool

    struct Item: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let icon: String
        let run: () -> Void
    }

    var items: [Item] {
        var out: [Item] = [
            Item(title: "Search Articles…", detail: "⌘K", icon: "magnifyingglass") { model.searchOpen = true },
            Item(title: "Add Feed…", detail: "⌘N", icon: "plus") { model.addFeedOpen = true },
            Item(title: "Refresh All", detail: "⌘R", icon: "arrow.clockwise") { Task { await model.refreshAll() } },
            Item(title: "Reading Mode", detail: "⌘.", icon: "text.aligncenter") { model.toggleReadingMode() },
            Item(title: "New Smart Feed…", detail: "⌥⌘N", icon: SidebarIcons.smart) {
                model.smartEditor = SmartFeed.blank
            },
            Item(title: "New Collection…", detail: "⇧⌘N", icon: "folder.badge.plus") { model.newCollection() },
            Item(title: "Import OPML…", detail: "", icon: "square.and.arrow.down") { model.chooseOPMLToImport() },
            Item(title: "Export OPML…", detail: "", icon: "square.and.arrow.up") { model.exportOPML() },
            Item(title: "Tidy Up", detail: "", icon: SidebarIcons.tidy) { model.selection = .tidy },
            Item(title: "Broken Feeds", detail: "", icon: "exclamationmark.triangle") { model.selection = .broken },
            Item(title: "Show Welcome", detail: "", icon: "hand.wave") { model.onboardingOpen = true },
            Item(title: "Reset \(AppPaths.appName)…", detail: "", icon: "arrow.counterclockwise") { model.resetOpen = true },
            Item(title: "Mark All as Read", detail: "⌥⌘K", icon: "checkmark.circle") { model.markAllRead() },
            Item(title: "Settings…", detail: "⌘,", icon: "gearshape") { model.settingsOpen = true },
        ]
        if model.canSummarize && model.current != nil {
            out.insert(Item(title: "Key Points", detail: "⇧⌘K", icon: "sparkle") { Task { await model.summarize() } }, at: 0)
        }
        if model.current != nil {
            out.insert(Item(title: model.listeningID == model.current?.id ? "Pause or Resume Listening" : "Listen to Article", detail: "⇧⌘L",
                            icon: "headphones") { model.toggleListen() }, at: 0)
        }
        if model.canPrioritize {
            out.append(model.usingPriority
                ? Item(title: "Sort by Newest", detail: "Sort", icon: "arrow.down") { model.sortChoice = .newest }
                : Item(title: "Sort by Priority", detail: "Sort", icon: "sparkle") { model.sortChoice = .priority })
        }
        for w in [TimeWindow.today, .week, .month] {
            out.append(Item(title: w.label, detail: "View", icon: SidebarIcons.window(w)) { model.selection = .window(w) })
        }
        out.append(Item(title: "Calendar", detail: "View", icon: "calendar.day.timeline.left") { model.selection = .calendar })
        out.append(Item(title: "Starred", detail: "View", icon: SidebarIcons.starred) { model.selection = .starred })
        out += model.smartFeeds.map { f in Item(title: f.name, detail: "Smart Feed", icon: f.icon) { model.selection = .smart(f.id) } }
        out += model.collections.map { c in Item(title: c.name, detail: "Collection", icon: c.icon) { model.selection = .collection(c.id) } }
        out += model.tags.map { tag in Item(title: tag.name, detail: "Tag", icon: SidebarIcons.tag) { model.selection = .tags([tag.id]) } }
        out += model.feeds.map { f in Item(title: f.displayTitle, detail: "Feed", icon: SidebarIcons.feedPage) {
            model.selection = .feed(f.id)
        } }
        return out
    }

    var filtered: [Item] {
        let q = query.lowercased().split(separator: " ")
        guard !q.isEmpty else { return Array(items.prefix(40)) }
        var out = items.filter { item in
            let hay = (item.title + " " + item.detail).lowercased()
            return q.allSatisfy { hay.contains($0) }
        }.prefix(40).map { $0 }
        // A pasted address: subscribe to it (YouTube, Reddit, Mastodon and Bluesky pages included).
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.contains(" "), typed.contains("."), let u = FeedFetcher.normalizedURL(typed), let host = u.host, host.contains(".") {
            out.insert(Item(title: "Subscribe to \(host)…", detail: "Add Feed", icon: "plus") {
                model.addFeedInput = typed; model.addFeedOpen = true
            }, at: 0)
        }
        // "Dec 3", "last Friday": go straight to that day in the calendar.
        if let day = DayParser.parse(query), day <= Date() {
            out.insert(Item(title: "Go to \(day.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))", detail: "Calendar",
                            icon: "calendar.day.timeline.left") { model.goToDay(day) }, at: 0)
        }
        return out
    }

    var body: some View {
        let list = filtered
        VStack(spacing: 0) {
            HStack(spacing: Tok.Space.s3) {
                Image(systemName: "magnifyingglass").font(t.icon(15)).foregroundStyle(t.p.textFaint)
                TextField("Type a command or a name…", text: $query)
                    .textFieldStyle(.plain).font(t.font(16)).foregroundStyle(t.p.text)
            }
                .padding(.horizontal, t.s(18)).padding(.vertical, t.s(15))
                .focused($focused)
                .onSubmit { run(list) }
                .onKeyPress(.downArrow) { index = min(index + 1, max(list.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .onChange(of: query) { _, _ in index = 0 }
            Rectangle().fill(t.p.hairline).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                            PaletteRow(item: item, on: i == index)
                            .contentShape(Rectangle())
                            .onTapGesture { index = i; run(list) }
                            .id(i)
                        }
                    }
                    .padding(Tok.Radius.padSurface)
                }
                .onChange(of: index) { _, i in proxy.scrollTo(i) }
            }
            .frame(maxHeight: 380)
        }
        .frame(width: t.s(Tok.Size.palette))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet))
        .elevation(.sheet, t)
        .onAppear { focused = true }
        .task {
            for delay in [0, 40, 120] {
                try? await Task.sleep(for: .milliseconds(delay))
                if !focused { focused = true }
            }
        }
    }

    func run(_ list: [Item]) {
        guard list.indices.contains(index) else { return }
        let item = list[index]
        model.paletteOpen = false
        DispatchQueue.main.async { item.run() }
    }
}

struct PaletteRow: View {
    @Environment(\.theme) var t
    let item: PaletteView.Item
    let on: Bool

    var body: some View {
        HStack(spacing: t.s(10)) {
            Image(systemName: item.icon).font(t.icon()).frame(width: t.s(Tok.Size.sideIcon + 2))
                .foregroundStyle(on ? t.p.text : t.p.textFaint)
            Text(item.title).font(t.font(Tok.Typo.body + 0.5)).foregroundStyle(t.p.text).lineLimit(1)
            Spacer()
            Text(item.detail).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
        }
        .padding(.horizontal, t.s(10)).frame(height: t.s(34))
        .background(on ? t.p.bgActive : Color.clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
    }
}
