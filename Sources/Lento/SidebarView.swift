// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

struct SidebarView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the traffic lights, then the app row (`.ps-sidebar-vault`).
            SidebarBar()
            appRow

            ScrollView {
                VStack(alignment: .leading, spacing: t.s(14)) {
                    VStack(alignment: .leading, spacing: 1) {
                        // The day's brief has its own row while AI is on.
                        if model.briefAvailable {
                            let n = model.unreadBriefs
                            row("Today so far", icon: "sparkles", selected: model.selection == .brief, trailing: n > 0 ? "\(n)" : nil) {
                                if model.selection == .brief { model.showBriefAgain() } else { model.selection = .brief }
                            }
                        }
                        // This year left the sidebar: the Calendar covers any day of it.
                        ForEach([TimeWindow.today, .week, .month], id: \.self) { w in
                            row(w.label, icon: SidebarIcons.window(w), selected: model.selection == .window(w)) { model.selection = .window(w) }
                        }
                        row("Calendar", icon: "calendar.day.timeline.left", selected: model.selection == .calendar) { model.selection = .calendar }
                        row("Starred", icon: SidebarIcons.starred, selected: model.selection == .starred) { model.selection = .starred }
                    }
                    if model.prefs.smartFeedsOnTop { smartSection }
                    collectionsSection
                    tagsSection
                    if !model.prefs.smartFeedsOnTop { smartSection }
                }
                .padding(.bottom, Tok.Space.s4)
            }
            .scrollIndicators(.never)

            foot
        }
        .padding(.horizontal, t.s(8))
        // A floating panel inset from the window, the traffic lights inside its top.
        .background(t.side.bg, in: RoundedRectangle(cornerRadius: t.s(16), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: t.s(16), style: .continuous).strokeBorder(t.side.border.opacity(0.6), lineWidth: 0.5))
        .environment(\.colorScheme, t.side.isDark ? .dark : .light)
    }

    var appRow: some View {
        HStack(spacing: Tok.Space.s2) {
            LogoTile(cut: t.side.bg).frame(width: t.s(17), height: t.s(17)).foregroundStyle(t.side.strong)
            Text(AppPaths.appName).font(t.font(Tok.Typo.sideRow, .semibold)).foregroundStyle(t.side.strong)
            Spacer(minLength: 0)
            PlainIconButton(symbol: "plus", help: "Add Feed (⌘N)", onSide: true, size: Tok.Size.iconButton) { model.addFeedOpen = true }
        }
        .frame(height: t.s(Tok.Size.iconButton))
        .padding(.leading, Tok.Space.s2).padding(.trailing, 0).padding(.bottom, t.s(14))
    }

    var foot: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Tidy Up lives in the menu and palette; here only as a quiet suggestion when there's something to tidy.
            // Broken feeds: only while some feeds keep failing.
            let broken = model.brokenFeeds.count
            if broken > 0 || model.selection == .broken {
                row(broken > 0 ? "\(broken) broken feed\(broken == 1 ? "" : "s")" : "Broken Feeds",
                    icon: "exclamationmark.triangle", selected: model.selection == .broken, small: true) { model.selection = .broken }
            }
            if model.tidySuggestions > 0 || model.selection == .tidy {
                row(model.tidySuggestions > 0 ? "Tidy up \(model.tidySuggestions) feed\(model.tidySuggestions == 1 ? "" : "s")" : "Tidy Up",
                    icon: SidebarIcons.tidy, selected: model.selection == .tidy, small: true) { model.selection = .tidy }
            }
            Text(model.statusLine).font(t.font(Tok.Typo.sideStatus)).foregroundStyle(t.side.faint)
                .padding(.horizontal, Tok.Space.s2).lineLimit(1)
        }
        .padding(.top, t.s(10)).padding(.bottom, Tok.Space.s3)
    }

    // MARK: Collections

    var visibleCollections: Set<Int64>? {
        let q = model.collectionFilter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        var keep: Set<Int64> = []
        for c in model.collections where c.name.lowercased().contains(q) { keep.insert(c.id) }
        for f in model.feeds where f.displayTitle.lowercased().contains(q) { keep.insert(f.collectionID) }
        // Keep ancestors so matches stay reachable.
        var frontier = Array(keep)
        while let id = frontier.popLast() {
            if let p = model.collections.first(where: { $0.id == id })?.parentID, !keep.contains(p) { keep.insert(p); frontier.append(p) }
        }
        return keep
    }

    var collectionsSection: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 1) {
            sectionHeader("Collections") {
                labelButton("plus", help: "New collection") { model.newCollection() }
            }
            .dropDestination(for: String.self) { items, _ in
                items.contains { model.handleDrop($0, onto: nil) }
            }
            if model.feeds.count > 24 || !model.collectionFilter.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease").font(t.icon(Tok.Icon.small)).foregroundStyle(t.side.faint)
                    TextField("Filter", text: $model.collectionFilter)
                        .textFieldStyle(.plain).font(t.font(Tok.Typo.small)).foregroundStyle(t.side.text)
                }
                .padding(.horizontal, Tok.Space.s2).frame(height: t.s(Tok.Size.smallButton))
                .background(t.side.well, in: RoundedRectangle(cornerRadius: Tok.Radius.sideRow))
                .padding(.bottom, Tok.Space.s1)
            }
            let roots = model.collections.filter { $0.parentID == nil }
            ForEach(roots) { c in CollectionRow(collection: c, depth: 0, visible: visibleCollections) }
        }
    }

    // MARK: Tags

    @ViewBuilder var tagsSection: some View {
        if !model.tags.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                sectionHeader("Tags") {
                    if case .tags(let s) = model.selection, s.count > 1 {
                        Button(model.tagMatchAll ? "All" : "Any") { model.tagMatchAll.toggle() }
                            .buttonStyle(.plain).font(t.font(Tok.Typo.tiny, .semibold)).foregroundStyle(t.side.muted)
                            .help("Articles must have all selected tags, or any of them")
                    }
                }
                ForEach(model.tags) { tag in
                    let selected: Bool = { if case .tags(let s) = model.selection { return s.contains(tag.id) }; return false }()
                    row(tag.name, icon: SidebarIcons.tag, selected: selected) {
                        model.toggleTag(tag.id, extend: NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift))
                    }
                    .contextMenu {
                        Button("Select with others (⌘-click)") { model.toggleTag(tag.id, extend: true) }
                        Button("Delete Tag", role: .destructive) {
                            try? model.store.deleteTag(tag.id); model.reloadSidebar(); model.reloadArticles()
                        }
                    }
                }
            }
        }
    }

    // MARK: Smart feeds

    @ViewBuilder var smartSection: some View {
        if !model.smartFeeds.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                sectionHeader("Smart Feeds") {
                    labelButton("plus", help: "New Smart Feed (⌥⌘N)") { model.smartEditor = SmartFeed.blank }
                }
                .contextMenu { smartPlacementMenu }
                ForEach(model.smartFeeds) { f in
                    let dependent = !f.rule.smartFeedReferences.isEmpty
                    let broken = model.smartFeedNeedsAttention(f)
                    row(f.name, icon: f.icon, selected: model.selection == .smart(f.id),
                        trailing: broken ? "exclamationmark.triangle" : dependent ? "link" : nil) { model.selection = .smart(f.id) }
                        .contextMenu {
                            Button("Edit Smart Feed…") { model.smartEditor = f }
                            Button("Duplicate") { model.duplicateSmartFeed(f) }
                            Divider()
                            smartPlacementMenu
                            Divider()
                            Button("Delete", role: .destructive) { model.deleteSmartFeed(f.id) }
                        }
                }
            }
        }
    }

    /// Where the Smart Feeds sit: above Collections or at the bottom (also in Settings › Theme).
    @ViewBuilder var smartPlacementMenu: some View {
        @Bindable var model = model
        Picker("Smart Feeds in the Sidebar", selection: $model.prefs.smartFeedsOnTop) {
            Text("Above Collections").tag(true)
            Text("At the Bottom").tag(false)
        }
    }

    // MARK: Building blocks

    /// `.ps-sidebar-label`: sentence case, faint, with an optional action on the right.
    func sectionHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(title).font(t.font(Tok.Typo.sideLabel, .medium)).foregroundStyle(t.side.faint)
            Spacer()
            trailing()
        }
        .padding(.horizontal, Tok.Space.s2).padding(.bottom, 5).frame(minHeight: t.s(20))
    }

    func labelButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(t.icon(Tok.Icon.inline)).foregroundStyle(t.side.faint)
                .frame(width: t.s(18), height: t.s(18)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help)
    }

    func row(_ title: String, icon: String, selected: Bool, trailing: String? = nil, small: Bool = false,
             action: @escaping () -> Void) -> some View {
        SideRow(title: title, icon: .symbol(icon), selected: selected, trailing: trailing, small: small, action: action)
    }
}

/// One symbol set for the whole sidebar.
enum SidebarIcons {
    static func window(_ w: TimeWindow) -> String {
        switch w {
        case .today: "sun.max"
        case .week: "calendar"
        case .month: "calendar.circle"
        case .year: "calendar.badge.clock"
        case .all: "tray.full"
        }
    }
    static let starred = "star", unsorted = "tray", collection = "folder", tag = "tag"
    static let smart = "line.3.horizontal.decrease.circle", tidy = "sparkles", feedPage = "dot.radiowaves.up.forward"
}

extension SmartFeed {
    static var blank: SmartFeed { SmartFeed(id: 0, name: "New Smart Feed", icon: SidebarIcons.smart, rule: SmartRule(), notify: false) }
}

enum SideIcon {
    case symbol(String)
    case feed(Feed)
}

/// `.ps-sidebar-row`: 13pt, 6×8 padding, 6pt corners, faint icon that turns strong when selected.
struct SideRow: View {
    @Environment(\.theme) var t
    let title: String
    let icon: SideIcon
    let selected: Bool
    var trailing: String? = nil
    var indent: CGFloat = 0
    var small = false
    var activity: FeedActivity? = nil
    var loading: Bool { activity?.loading ?? false }
    /// The last fetch failed: a small dot, the error as its tooltip.
    var warning: String? = nil
    let action: () -> Void
    @State var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: t.s(10)) {
                Group {
                    switch icon {
                    case .symbol(let name):
                        Image(systemName: name).font(t.icon(Tok.Icon.side)).symbolRenderingMode(.monochrome)
                            .foregroundStyle(selected ? t.p.onAccent : t.side.faint)
                    case .feed(let f):
                        FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 15, onSide: true)
                    }
                }
                .frame(width: t.s(Tok.Size.sideIcon))
                Text(title).font(t.font(small ? Tok.Typo.sideSub : Tok.Typo.sideRow, selected ? .medium : .regular)).lineLimit(1)
                    .foregroundStyle(selected ? t.p.onAccent : small ? t.side.muted : t.side.text)
                Spacer(minLength: 0)
                if loading {
                    ProgressView().controlSize(.small).scaleEffect(0.62)
                        .tint(selected ? t.p.onAccent : t.side.muted)
                        .colorScheme(selected ? (t.p.onAccent == .white ? .dark : .light) : (t.side.isDark ? .dark : .light))
                        .frame(width: t.s(12), height: t.s(12))
                        .help("Refreshing…")
                } else if let warning {
                    Circle().fill(selected ? t.p.onAccent.opacity(0.85) : t.p.gold)
                        .frame(width: t.s(6), height: t.s(6)).frame(width: t.s(12), height: t.s(12))
                        .help(warning)
                } else if let trailing { Image(systemName: trailing).font(t.icon(Tok.Icon.small - 1)).foregroundStyle(selected ? t.p.onAccent.opacity(0.8) : t.side.faint) }
            }
            .padding(.leading, Tok.Space.s2 + indent).padding(.trailing, Tok.Space.s2)
            .frame(height: t.s(small ? Tok.Size.sideSubRow : Tok.Size.sideRow))
            // Bear's pill: the selected row is filled with the theme accent; hover is a faint neutral pill.
            .background(selected ? t.p.accent : hover ? t.side.hover : .clear, in: RoundedRectangle(cornerRadius: t.s(10), style: .continuous))
            .shadow(color: selected ? t.p.accent.opacity(0.35) : .clear, radius: 6, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Tok.Motion.out(Tok.Motion.quick)) { hover = h } }
    }
}

struct CollectionRow: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let collection: FeedCollection
    let depth: Int
    let visible: Set<Int64>?
    @State var name = ""
    @State var targeted = false

    var children: [FeedCollection] { model.collections.filter { $0.parentID == collection.id } }
    var feeds: [Feed] {
        let q = model.collectionFilter.trimmingCharacters(in: .whitespaces).lowercased()
        let all = model.feeds.filter { $0.collectionID == collection.id }
        guard !q.isEmpty, !collection.name.lowercased().contains(q) else { return all }
        return all.filter { $0.displayTitle.lowercased().contains(q) }
    }

    var expanded: Bool { !collection.collapsed || visible != nil }

    /// Unsorted is a tray; other collections show the symbol the user chose, a folder by default.
    var icon: String { collection.isSystem ? SidebarIcons.unsorted : (collection.icon.isEmpty ? SidebarIcons.collection : collection.icon) }

    var body: some View {
        if (visible == nil || visible!.contains(collection.id)) && !(collection.isSystem && feeds.isEmpty && children.isEmpty) {
            VStack(alignment: .leading, spacing: 1) {
                header
                if expanded {
                    ForEach(children) { CollectionRow(collection: $0, depth: depth + 1, visible: visible) }
                    // Lazy: a collection of hundreds of feeds builds only the rows on screen.
                    LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(feeds) { f in
                        SideRow(title: f.displayTitle, icon: .feed(f), selected: model.selection == .feed(f.id),
                                indent: CGFloat(depth) * Tok.Space.s4 + t.s(Tok.Size.sideIcon + 10), small: true,
                                activity: model.activity(f.id),
                                warning: f.isBroken(after: model.prefs.brokenAfter) ? FetchProblem(raw: f.lastError ?? "").message : nil) { model.openFeed(f.id) }
                            .draggable("feed:\(f.id)")
                            .contextMenu {
                                Button("Open Feed Page") { model.openFeed(f.id) }
                                Button("Refresh") { Task { await model.refresh(feedID: f.id) } }
                                Button("Mark All Read") { model.markAllRead(feedID: f.id) }
                                Button("Change Feed Address…") { model.changeAddressInput = f.url; model.changingAddress = f.id }
                                if f.isBroken(after: model.prefs.brokenAfter) { Button("Show Broken Feeds") { model.selection = .broken } }
                                Divider()
                                Button("Feed Settings…") { model.feedSettingsFor = f.id }
                                Toggle("Notify of New Articles", isOn: Binding(get: { f.notify }, set: { model.setFeedNotify(f.id, $0) }))
                                Button("Refresh Icon") { Favicons.shared.refresh(siteURL: f.siteURL, feedURL: f.url, iconURL: f.iconURL) }
                                Button("Unsubscribe…", role: .destructive) { model.confirmUnsubscribe = f.id }
                            }
                    }
                    }
                }
            }
        }
    }

    @State var hoverHeader = false

    /// Disclosure on the trailing edge, so collection icons line up with the rows above.
    /// Shown on hover, and always while collapsed so hidden feeds are discoverable.
    @ViewBuilder var disclosure: some View {
        if !(children.isEmpty && feeds.isEmpty) {
            Button {
                model.toggleCollapsed(collection.id)   // instant: animating it relaid the whole sidebar
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: t.s(9), weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .animation(.easeOut(duration: 0.12), value: expanded)
                    .foregroundStyle(t.side.faint)
                    .frame(width: t.s(Tok.Size.sideRow), height: t.s(Tok.Size.sideRow)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hoverHeader || !expanded ? 1 : 0)
            .help(expanded ? "Collapse" : "Expand")
        }
    }

    var header: some View {
        HStack(spacing: 0) {
            if model.renamingCollection == collection.id {
                Image(systemName: icon).font(t.icon(Tok.Icon.side)).foregroundStyle(t.side.faint).frame(width: t.s(Tok.Size.sideIcon))
                    .padding(.leading, Tok.Space.s2)
                TextField("Name", text: $name)
                    .textFieldStyle(.plain).font(t.font(Tok.Typo.sideRow)).foregroundStyle(t.side.strong).padding(.leading, t.s(10))
                    .onAppear { name = collection.name }
                    .onSubmit { commitRename() }
                    .onExitCommand { model.renamingCollection = nil }
            } else {
                SideRow(title: collection.name, icon: .symbol(icon), selected: model.selection == .collection(collection.id)) {
                    model.selection = .collection(collection.id)
                }
                .overlay(alignment: .trailing) { disclosure }
            }
        }
        .onHover { hoverHeader = $0 }
        .padding(.leading, CGFloat(depth) * Tok.Space.s4)
        .background(targeted ? t.side.sel : .clear, in: RoundedRectangle(cornerRadius: Tok.Radius.sideRow))
        .draggable("collection:\(collection.id)")
        .dropDestination(for: String.self) { items, _ in
            items.contains { model.handleDrop($0, onto: collection.id) }
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button("New Collection Inside") { model.newCollection(parent: collection.id) }
            if !collection.isSystem {
                Button("Edit Collection…") { model.collectionSheet = .edit(collection.id) }
                Button("Rename") { model.renamingCollection = collection.id }
                Button("Change Icon…") { model.collectionSheet = .edit(collection.id) }
                Button("Move to Top Level") { _ = model.handleDrop("collection:\(collection.id)", onto: nil) }
                Divider()
                Button("Delete Collection", role: .destructive) {
                    try? model.store.deleteCollection(collection.id); model.reloadSidebar(); model.reloadArticles()
                }
            }
        }
    }

    func commitRename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { try? model.store.renameCollection(collection.id, to: n) }
        model.renamingCollection = nil
        model.reloadSidebar()
    }
}
