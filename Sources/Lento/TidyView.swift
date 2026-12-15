// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import Storage

struct TidyView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var selected: Set<Int64> = []
    @State var health: [FeedHealth] = []
    @State var groups: [TidyGroup: [FeedHealth]] = [:]
    @State var showThresholds = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
        // Keep the scroll view below the titlebar, like the list and reader panes.
        Color.clear.frame(height: Tok.Size.titlebar)
        ScrollView {
            VStack(alignment: .leading, spacing: Tok.Space.s6) {
                VStack(alignment: .leading, spacing: Tok.Space.s2) {
                    Text("Tidy Up").font(t.serif(Tok.Typo.pageTitle, .bold)).foregroundStyle(t.p.text)
                    Text("Feeds worth a second look, and old articles you can let go. Removing feeds saves an OPML backup first, and you can undo.")
                        .font(t.font(Tok.Typo.pageSubtitle)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, Tok.Space.s2)

                ForEach(TidyGroup.allCases, id: \.self) { g in
                    if let list = groups[g], !list.isEmpty { group(g, list) }
                }
                if groups.values.allSatisfy(\.isEmpty) {
                    Card {
                        HStack(spacing: Tok.Space.s3) {
                            LogoMark().frame(width: t.s(20), height: t.s(17)).foregroundStyle(t.p.textFaint)
                            Text("Everything looks tidy.").font(t.font(Tok.Typo.emptyLine)).foregroundStyle(t.p.textMuted)
                        }
                    }
                }

                storage

                VStack(alignment: .leading, spacing: Tok.Space.s2) {
                    Button { withAnimation(Tok.Motion.out(Tok.Motion.base)) { showThresholds.toggle() } } label: {
                        SectionLabel("Rules") {
                            Image(systemName: "chevron.right").font(.system(size: t.s(9), weight: .semibold))
                                .rotationEffect(.degrees(showThresholds ? 90 : 0)).foregroundStyle(t.p.textFaint)
                        }
                        .padding(.horizontal, Tok.Space.s1).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showThresholds { thresholds }
                }

                allFeeds
            }
            .frame(maxWidth: t.s(Tok.Size.pageColumn + 60), alignment: .leading)
            .padding(.horizontal, Tok.Space.s6).padding(.bottom, Tok.Space.s7 * 2)
            .frame(maxWidth: .infinity)
        }
        }
        .background(t.p.bg)
        .overlay(alignment: .bottom) {
            if !selected.isEmpty {
                HStack(spacing: Tok.Space.s2) {
                    Text("\(selected.count) selected").font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                    Spacer()
                    PillButton(title: "Clear") { selected = [] }
                    PillButton(title: "Remove \(selected.count) feed\(selected.count == 1 ? "" : "s")", primary: true) {
                        model.unsubscribe(Array(selected)); selected = []; reload()
                    }
                }
                .padding(Tok.Space.s3)
                .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                .elevation(.pop, t)
                .padding(Tok.Space.s5).frame(maxWidth: 620)
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.prefs.tidy) { _, _ in reload() }
        .onChange(of: model.feeds) { _, _ in reload() }
    }

    func reload() {
        health = model.store.health(windowDays: model.prefs.tidy.windowDays)
        groups = TidyRules.classify(health, thresholds: model.prefs.tidy)
        selected = selected.intersection(Set(health.map(\.feedID)))
        model.updateTidySuggestions()
    }

    var storage: some View {
        @Bindable var model = model
        return SettingsGroup(title: "Storage") {
            SettingsRow(label: "Library", hint: "\(model.store.articleCount()) articles · \(byteString(model.store.fileSize()))") {
                HStack {
                    PillButton(title: "Tidy now") { model.tidyNow(vacuum: false); reload() }
                    PillButton(title: "Compact (VACUUM)") { model.tidyNow(vacuum: true); reload() }
                }
            }
            SettingsRow(label: "Thumbnails", hint: "Small list pictures, \(byteString(Int64(ThumbnailStore.shared.bytes))). They come back as you read.") {
                PillButton(title: "Clear") { Task { await ThumbnailStore.shared.clear(); reload() } }
            }
            SettingsRow(label: "Keep read articles", hint: "Forever unless you choose. Starred and tagged articles are never deleted.") {
                Picker("", selection: $model.prefs.retention.defaultDays) {
                    ForEach(RetentionPolicy.choices, id: \.self) { Text(RetentionPolicy.label($0)).tag($0) }
                }.labelsHidden().frame(width: 130)
            }
            SettingsRow(label: "Keep downloaded full text", hint: "Full articles Lento saved, so they still open when the site drops them.") {
                Picker("", selection: $model.prefs.retention.fullTextDays) {
                    ForEach([30, 90, 365, 0], id: \.self) { Text(RetentionPolicy.label($0)).tag($0) }
                }.labelsHidden().frame(width: 130)
            }
            ForEach(model.collections.filter { c in !c.isSystem || model.feeds.contains { $0.collectionID == c.id } }) { c in
                SettingsRow(label: c.name, hint: "Keep read articles in this collection") {
                    Picker("", selection: Binding(get: { c.retentionDays ?? -1 }, set: { v in
                        try? model.store.setCollectionRetention(c.id, days: v < 0 ? nil : v); model.reloadSidebar()
                    })) {
                        Text("Default").tag(-1)
                        ForEach(RetentionPolicy.choices, id: \.self) { Text(RetentionPolicy.label($0)).tag($0) }
                    }.labelsHidden().frame(width: 130)
                }
            }
        }
    }

    func group(_ g: TidyGroup, _ list: [FeedHealth]) -> some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            HStack(spacing: Tok.Space.s2) {
                Image(systemName: g.symbol).font(t.icon()).foregroundStyle(g == .broken ? t.p.danger : t.p.textFaint)
                Text(g.title).font(t.font(Tok.Typo.rowTitle, .semibold)).foregroundStyle(t.p.text)
                Spacer()
                Button("Select All") { selected.formUnion(list.map(\.feedID)) }
                    .buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
            }
            Text(g.explanation(model.prefs.tidy)).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textFaint)
            VStack(spacing: 0) { ForEach(list) { healthRow($0) } }
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        }
    }

    func healthRow(_ h: FeedHealth) -> some View {
        let on = selected.contains(h.feedID)
        let feed = model.feed(h.feedID)
        return HStack(spacing: Tok.Space.s3) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(t.icon(15))
                .foregroundStyle(on ? t.p.accent : t.p.borderStrong)
            FeedIcon(iconURL: feed?.iconURL, siteURL: feed?.siteURL, feedURL: h.url, title: h.title.isEmpty ? h.url : h.title, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Button { model.detail = .feed(h.feedID); model.selection = .feed(h.feedID) } label: {
                    Text(h.title.isEmpty ? h.url : h.title).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text).lineLimit(1)
                }.buttonStyle(.plain)
                Text(details(h)).font(t.font(Tok.Typo.tiny + 0.5)).foregroundStyle(t.p.textFaint).lineLimit(1)
            }
            Spacer()
            Text(byteString(Int64(h.storageBytes))).font(t.font(Tok.Typo.tiny + 0.5)).foregroundStyle(t.p.textFaint).monospacedDigit()
        }
        .padding(.horizontal, Tok.Space.s4).padding(.vertical, t.s(10))
        .contentShape(Rectangle())
        .onTapGesture { if on { selected.remove(h.feedID) } else { selected.insert(h.feedID) } }
        .overlay(alignment: .bottom) { Rectangle().fill(t.p.hairline).frame(height: 1).padding(.horizontal, Tok.Space.s4) }
    }

    func details(_ h: FeedHealth) -> String {
        var parts = ["\(h.receivedInWindow) received", "\(h.openedInWindow) opened"]
        parts.append("last opened " + (h.lastOpenedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "never"))
        parts.append("last post " + (h.lastPostedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "never"))
        if let e = h.lastError { parts.append(FetchProblem(raw: e).message) }
        return parts.joined(separator: " · ")
    }

    var thresholds: some View {
        @Bindable var model = model
        return VStack(spacing: 0) {
            SettingsRow(label: "Look-back window", hint: "Used for Never read and Rarely read.") {
                Stepper("\(model.prefs.tidy.windowDays) days", value: $model.prefs.tidy.windowDays, in: 14...365, step: 7)
            }
            SettingsRow(label: "Rarely read below") {
                Stepper("\(Int(model.prefs.tidy.rarelyPercent))%", value: $model.prefs.tidy.rarelyPercent, in: 1...50, step: 1)
            }
            SettingsRow(label: "Gone quiet after") {
                Stepper("\(model.prefs.tidy.quietMonths) months", value: $model.prefs.tidy.quietMonths, in: 1...24)
            }
            SettingsRow(label: "Broken after failing for") {
                Stepper("\(model.prefs.tidy.brokenDays) days", value: $model.prefs.tidy.brokenDays, in: 1...60)
            }
        }
        .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
    }

    var allFeeds: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            SectionLabel("All feeds, largest first").padding(.horizontal, Tok.Space.s1)
            VStack(spacing: 0) { ForEach(health.sorted { $0.storageBytes > $1.storageBytes }) { healthRow($0) } }
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        }
    }
}

