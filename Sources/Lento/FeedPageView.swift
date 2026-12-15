// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import Storage

/// Header shared by a subscribed feed's page and the preview before subscribing: Poiesis's home
/// header (big serif title, muted meta line) with the feed's icon.
struct FeedHeader: View {
    @Environment(\.theme) var t
    let title: String
    let description: String?
    let iconURL: String?
    let siteURL: String?
    var feedURL: String? = nil
    var titleSize: CGFloat = Tok.Typo.pageTitle

    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            FeedIcon(iconURL: iconURL, siteURL: siteURL, feedURL: feedURL, title: title, size: 44)
                .padding(.bottom, Tok.Space.s2)
            Text(title).font(t.serif(titleSize, .bold)).foregroundStyle(t.p.text).textSelection(.enabled)
            if let d = description, !d.isEmpty {
                Text(d).font(t.font(Tok.Typo.pageSubtitle)).foregroundStyle(t.p.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = siteURL, let u = URL(string: s) {
                Link(destination: u) {
                    Text(u.host ?? s).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.accent)
                }
                .linkCursor()
            }
        }
    }
}

/// A figure and its label, as in Poiesis's stats rows.
struct Stat: View {
    @Environment(\.theme) var t
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(t.font(Tok.Typo.rowTitle, .semibold)).foregroundStyle(t.p.text).monospacedDigit().lineLimit(1)
            Text(label).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FeedPageView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let feedID: Int64
    @State var scope: TimeWindow = .month
    @State var note = ""

    var body: some View {
        if let f = model.feed(feedID) {
            content(f)
                .onAppear { note = f.note ?? "" }
                .onChange(of: feedID) { _, _ in note = model.feed(feedID)?.note ?? "" }
        } else {
            EmptyState(icon: "questionmark", title: "This feed is gone", line: "It was removed from your library.")
                .background(t.p.bg)
        }
    }

    func content(_ f: Feed) -> some View {
        let perWeek = model.store.postsPerWeek(feedID: f.id)
        let recent = model.store.articles(ArticleQuery(source: .feed(f.id), window: scope, limit: 40))
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tok.Space.s5) {
                    FeedHeader(title: f.displayTitle, description: Self.shortDescription(f.feedDescription),
                               iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url)

                    // One quiet line of facts, then the two things you do with a feed.
                    Text(facts(f, perWeek: perWeek)).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                        .padding(.top, -Tok.Space.s2)
                    HStack(spacing: Tok.Space.s2) {
                        PillButton(title: "Feed Settings…", icon: "slider.horizontal.3") { model.feedSettingsFor = f.id }
                        PillButton(title: "Unsubscribe…") { model.confirmUnsubscribe = f.id }
                    }

                    if let err = f.lastError, f.failingSince != nil { ProblemNotice(feed: f, raw: err) }

                    TextField("Why you follow this feed…", text: $note, axis: .vertical)
                        .textFieldStyle(.plain).font(t.serif(Tok.Typo.rowTitle)).foregroundStyle(t.p.text)
                        .padding(.horizontal, t.s(20)).padding(.vertical, Tok.Space.s4)
                        .background(t.p.bg, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface).strokeBorder(t.p.border))
                        .onChange(of: note) { _, v in try? model.store.setFeedNote(f.id, v) }

                    VStack(alignment: .leading, spacing: Tok.Space.s2) {
                        SectionLabel("Recent") { ScopeBar(scope: $scope) }
                        if recent.isEmpty {
                            Text("No articles in this period.").font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textFaint)
                                .padding(.vertical, Tok.Space.s2)
                        }
                        VStack(spacing: 0) {
                            ForEach(recent) { a in
                                Button {
                                    model.selection = .feed(f.id)
                                    model.selectedArticleID = a.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(alignment: .firstTextBaseline) {
                                            Text(a.title.isEmpty ? "Untitled" : a.title)
                                                .font(t.font(Tok.Typo.rowTitle, a.read ? .regular : .semibold))
                                                .foregroundStyle(a.read ? t.p.textMuted : t.p.text).lineLimit(1)
                                            Spacer(minLength: Tok.Space.s3)
                                            Text(a.date.shortRelative).font(t.font(Tok.Typo.rowMeta)).foregroundStyle(t.p.textFaint).monospacedDigit()
                                        }
                                        if !a.preview.isEmpty {
                                            Text(a.preview).font(t.font(Tok.Typo.rowExcerpt)).foregroundStyle(t.p.textMuted).lineLimit(1)
                                        }
                                    }
                                    .padding(.vertical, t.s(10))
                                    .overlay(alignment: .bottom) { Rectangle().fill(t.p.hairline).frame(height: 1) }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: t.s(Tok.Size.pageColumn - 120), alignment: .leading)
                .padding(.horizontal, Tok.Space.s6).padding(.top, Tok.Space.s2).padding(.bottom, Tok.Space.s7)
                .frame(maxWidth: .infinity)
            }
        }
        .background(t.p.bg)
    }

    func facts(_ f: Feed, perWeek: Double) -> String {
        var parts = [FeedStore.frequencyLabel(perWeek: perWeek)]
        if f.fullText { parts.append("Full articles") }
        if f.readAsBrowser { parts.append("Read as a browser") }
        parts.append("Following since \(f.subscribedAt.formatted(.dateTime.month(.abbreviated).day().year()))")
        return parts.joined(separator: " · ")
    }

    /// The feed's own description, cut to its first two sentences.
    static func shortDescription(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, stop in
            if let s { sentences.append(s.trimmingCharacters(in: .whitespaces)) }
            if sentences.count == 2 { stop = true }
        }
        let out = sentences.joined(separator: " ")
        return out.count > 280 ? String(out.prefix(277)) + "…" : out
    }
}

/// A feed's settings, in the same sheet style as the app's: what it is, how it's doing, and how
/// Lento treats it.
struct FeedSettingsSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let feedID: Int64
    @State var tagsKey = UUID()

    var body: some View {
        ZStack {
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea().onTapGesture { close() }
            if let f = model.feed(feedID) { card(f) }
        }
        .onExitCommand { close() }
    }

    func card(_ f: Feed) -> some View {
        let health = model.store.health(windowDays: 90).first { $0.feedID == f.id }
        let perWeek = model.store.postsPerWeek(feedID: f.id)
        let feedTags = model.store.tags(forFeed: f.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Tok.Space.s3) {
                FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 28)
                    .clipShape(RoundedRectangle(cornerRadius: t.s(7), style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Feed Settings").font(t.font(18, .semibold)).foregroundStyle(t.p.text)
                    Text(f.displayTitle).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
                }
                Spacer()
                PlainIconButton(symbol: "xmark", help: "Close (Esc)") { close() }
            }
            .padding(.horizontal, t.s(24)).padding(.top, t.s(20)).padding(.bottom, Tok.Space.s3)

            VStack(alignment: .leading, spacing: Tok.Space.s4) {
                    Card {
                        SectionLabel("At a glance")
                        HStack(spacing: Tok.Space.s3) {
                            Stat(label: "Posting", value: FeedStore.frequencyLabel(perWeek: perWeek))
                            Stat(label: "Last post", value: f.lastPostedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "—")
                            Stat(label: "Subscribed", value: f.subscribedAt.formatted(date: .abbreviated, time: .omitted))
                        }
                        HStack(spacing: Tok.Space.s3) {
                            Stat(label: "Opened", value: "\(health?.openedTotal ?? 0)")
                            Stat(label: "Read rate, 90 days", value: health.map { "\(Int(($0.readRate * 100).rounded()))%" } ?? "—")
                            Stat(label: "Status", value: f.isBroken(after: model.prefs.brokenAfter) ? "Broken" : f.failingSince != nil ? "Failed \(f.failCount)×" : "Healthy")
                        }
                        if let err = f.lastError, f.failingSince != nil { ProblemNotice(feed: f, raw: err) }
                    }

                    VStack(spacing: 0) {
                        SettingsRow(label: "Collection") {
                            Picker("", selection: Binding(get: { f.collectionID }, set: { id in
                                try? model.store.setFeedCollection(f.id, id); model.reloadSidebar(); model.reloadArticles()
                            })) {
                                ForEach(model.collections) { c in Text(c.name).tag(c.id) }
                            }
                            .labelsHidden().frame(width: 200)
                        }
                        SettingsRow(label: "Tags") {
                            TagEditor(all: model.tags, current: feedTags) { names in
                                try? model.store.setTags(forFeed: f.id, names: names); model.reloadSidebar(); model.reloadArticles(); tagsKey = UUID()
                            }
                            .id(tagsKey).frame(width: 240)
                        }
                        SettingsRow(label: "Feed address") {
                            HStack(spacing: Tok.Space.s2) {
                                Text(f.url).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                CopyButton(value: f.url)
                                Button("Change…") { close(); model.changeAddressInput = f.url; model.changingAddress = f.id }
                                    .buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
                            }
                            .frame(maxWidth: 300, alignment: .trailing)
                        }
                        if let site = f.siteURL, !site.isEmpty {
                            SettingsRow(label: "Site address") {
                                HStack(spacing: Tok.Space.s2) {
                                    Text(site).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                    CopyButton(value: site)
                                }
                                .frame(maxWidth: 300, alignment: .trailing)
                            }
                        }
                        SettingsRow(label: "Notify me of new articles", hint: "One notification after a refresh, however many arrive.") {
                            Toggle("", isOn: Binding(get: { f.notify }, set: { v in model.setFeedNotify(f.id, v) }))
                                .toggleStyle(.ps).labelsHidden()
                        }
                        SettingsRow(label: "Always open the website", hint: "Show this feed's articles as the web page instead of in the reader.") {
                            Toggle("", isOn: Binding(get: { model.webFeeds.contains(f.id) }, set: { v in
                                if v { model.webFeeds.insert(f.id) } else { model.webFeeds.remove(f.id) }
                            })).toggleStyle(.ps).labelsHidden()
                        }
                        SettingsRow(label: "Load full article", hint: "For feeds that only send a teaser: fetch the page and keep just the text.") {
                            Toggle("", isOn: Binding(get: { f.fullText }, set: { v in try? model.store.setFeedFullText(f.id, v); model.reloadSidebar() }))
                                .toggleStyle(.ps).labelsHidden()
                        }
                        SettingsRow(label: "Read as a browser", hint: f.readAsBrowser
                                    ? "On: Lento asks for this feed with Safari's user agent, still adding its own name."
                                    : "For sites that block feed readers. Off: Lento only uses its own name.") {
                            Toggle("", isOn: Binding(get: { f.readAsBrowser }, set: { v in model.setReadAsBrowser(f.id, v) }))
                                .toggleStyle(.ps).labelsHidden()
                        }
                    }
                    .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))

                    VStack(alignment: .leading, spacing: Tok.Space.s2) {
                        SectionLabel("Muted in this feed")
                        MuteEditor(feedID: f.id)
                    }
                }
                .padding(.horizontal, t.s(24)).padding(.bottom, t.s(20))

            HStack {
                PillButton(title: "Unsubscribe…", danger: true) { close(); model.confirmUnsubscribe = f.id }
                Spacer()
                PillButton(title: "Done", primary: true) { close() }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, t.s(24)).padding(.vertical, t.s(14))
            .background(t.p.soft.opacity(0.6))
            .overlay(alignment: .top) { Rectangle().fill(t.p.hairline).frame(height: 0.5) }
        }
        .frame(width: t.s(600))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous).strokeBorder(t.p.border.opacity(0.7)))
        .elevation(.pop, t)
    }

    func close() { model.feedSettingsFor = nil }
}


/// A failed refresh, calmly: a small warning icon, one plain sentence, an action, and the raw
/// error tucked under Details.
struct ProblemNotice: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let feed: Feed
    let raw: String
    @State var details = false
    @State var retrying = false

    var body: some View {
        let p = FetchProblem(raw: raw)
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Tok.Space.s2) {
                Image(systemName: "exclamationmark.triangle").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.gold)
                Text(p.message).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Tok.Space.s3) {
                switch p.action {
                case .retry:
                    Button(retrying ? "Trying…" : "Try Again") {
                        retrying = true
                        Task { await model.refresh(feedID: feed.id); retrying = false }
                    }.disabled(retrying)
                case .findFeed:
                    Button("Find the Feed Again") {
                        // Look on the site for its current feed and swap it in, keeping everything.
                        model.changeAddressInput = feed.siteURL ?? URL(string: feed.url)?.host ?? feed.url
                        model.changingAddress = feed.id
                    }
                case .none: EmptyView()
                }
                Button(details ? "Hide Details" : "Details") { details.toggle() }
            }
            .buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent)
            .padding(.leading, t.s(20))
            if details {
                Text(raw).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).textSelection(.enabled)
                    .padding(.leading, t.s(20))
            }
        }
        .padding(t.s(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.p.soft, in: RoundedRectangle(cornerRadius: Tok.Radius.surface, style: .continuous))
    }
}
