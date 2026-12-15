// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import UniformTypeIdentifiers
import ReaderCore

/// Add a feed, in the Settings sheet's language: a centred card over a scrim, a big address field
/// that looks for feeds as you type, found feeds as cards, a preview of the chosen one, a
/// collection picker in pills, and Subscribe. Drop an OPML file on it to import.
struct AddFeedSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    enum Phase: Equatable { case empty, loading, found, notFound, failed(String) }

    @State var input = ""
    @State var phase: Phase = .empty
    @State var feeds: [DiscoveredFeed] = []
    @State var selected = 0
    @State var collectionID: Int64 = 0
    @State var dropHover = false
    @FocusState var fieldFocused: Bool

    var chosen: DiscoveredFeed? { feeds.indices.contains(selected) ? feeds[selected] : nil }

    var body: some View {
        ZStack {
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea().onTapGesture { close() }
            card
        }
        .onAppear {
            collectionID = model.store.unsortedID
            input = model.addFeedInput
            fieldFocused = true
            if let s = Launch.addFeedState { applyDemoState(s) }
        }
        .onExitCommand { close() }
    }

    var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Tok.Space.s3) {
                Image(systemName: "dot.radiowaves.up.forward")
                    .font(.system(size: t.s(16), weight: .semibold)).foregroundStyle(t.p.onAccent)
                    .frame(width: t.s(36), height: t.s(36))
                    .background(t.p.accent.gradient, in: RoundedRectangle(cornerRadius: t.s(10), style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Add a Feed").font(t.font(18, .semibold)).foregroundStyle(t.p.text)
                    Text("Follow a blog, magazine or newsletter").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                }
                Spacer()
                PlainIconButton(symbol: "xmark", help: "Close (Esc)") { close() }
            }
            .padding(.bottom, t.s(18))

            addressField

            Group {
                switch phase {
                case .empty: emptyState
                case .loading: loadingState
                case .notFound: message(icon: "questionmark.circle", title: "No feed found there",
                                        line: "Try the site's home page, or paste the feed link itself (it often ends in /feed or .xml).")
                case .failed(let why): message(icon: "wifi.exclamationmark", title: "Couldn't reach that site", line: why)
                case .found: foundState
                }
            }
            .padding(.top, Tok.Space.s4)
            .padding(.bottom, t.s(20))
            }
            .padding([.horizontal, .top], t.s(24))

            footer
        }
        .frame(width: t.s(560))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous)
            .strokeBorder(dropHover ? t.p.accent : t.p.border.opacity(0.7), style: StrokeStyle(lineWidth: dropHover ? 2 : 1, dash: dropHover ? [6, 4] : [])))
        .elevation(.pop, t)
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: { $0.isFileURL && ["opml", "xml"].contains($0.pathExtension.lowercased()) }) else {
                if let u = urls.first(where: { !$0.isFileURL }) { input = u.absoluteString; return true }
                return false
            }
            close(); model.importOPML(from: u); return true
        } isTargeted: { dropHover = $0 }
    }

    var footer: some View {
            HStack(spacing: Tok.Space.s2) {
                Button { close(); model.chooseOPMLToImport() } label: {
                    Label("Import OPML…", systemImage: "square.and.arrow.down").font(t.font(Tok.Typo.small))
                }.buttonStyle(.plain).foregroundStyle(t.p.textMuted).help("Or drop an OPML file here").linkCursor()
                Spacer()
                PillButton(title: "Cancel") { close() }
                PillButton(title: "Subscribe", primary: true) { subscribe() }
                    .disabled(chosen == nil).opacity(chosen == nil ? 0.5 : 1)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, t.s(24)).padding(.vertical, t.s(14))
            .background(t.p.soft.opacity(0.6))
            .overlay(alignment: .top) { Rectangle().fill(t.p.hairline).frame(height: 0.5) }
    }

    var addressField: some View {
        HStack(spacing: Tok.Space.s3) {
            Image(systemName: "link").font(.system(size: t.s(15), weight: .medium)).foregroundStyle(t.p.textFaint)
            TextField("Paste a site, feed, YouTube, Reddit or Mastodon link", text: $input)
                .textFieldStyle(.plain).font(t.font(Tok.Typo.body + 2)).foregroundStyle(t.p.text)
                .focused($fieldFocused)
                .onSubmit { if phase == .found { subscribe() } else { Task { await look(force: true) } } }
            if phase == .loading { ProgressView().controlSize(.small) }
            else if !input.isEmpty {
                Button { input = ""; phase = .empty; feeds = [] } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(t.p.textFaint)
                }.buttonStyle(.plain).help("Clear")
            }
        }
        .padding(.horizontal, t.s(14)).frame(height: t.s(46))
        .background(t.p.soft, in: RoundedRectangle(cornerRadius: t.s(12), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: t.s(12), style: .continuous)
            .strokeBorder(fieldFocused ? t.p.accent.opacity(0.6) : .clear, lineWidth: 1.5))
        .background(RoundedRectangle(cornerRadius: t.s(15), style: .continuous)
            .fill(t.p.accent.opacity(fieldFocused ? 0.12 : 0)).padding(-3))
        .animation(Tok.Motion.out(Tok.Motion.base), value: fieldFocused)
        .task(id: input) { await look(force: false) }
    }

    var emptyState: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            Text("Paste any site address. Lento finds its feed for you.")
                .font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted)
            HStack(spacing: Tok.Space.s2) {
                Text("Try").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                ForEach(["adro.rocks", "ravenshelf.com", "sixcolors.com"], id: \.self) { ex in
                    Button { input = ex } label: { Label(ex, systemImage: "globe").labelStyle(.titleAndIcon) }.buttonStyle(.plain)
                        .font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent)
                        .padding(.horizontal, t.s(10)).frame(height: t.s(24))
                        .background(t.p.accentSoft, in: Capsule()).linkCursor()
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: t.s(70), alignment: .topLeading)
    }

    var loadingState: some View {
        HStack(spacing: Tok.Space.s3) {
            ProgressView().controlSize(.small)
            Text("Looking for feeds on \((FeedFetcher.normalizedURL(input)?.host ?? input))…").font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted)
        }
        .frame(maxWidth: .infinity, minHeight: t.s(70), alignment: .leading)
    }

    func message(icon: String, title: String, line: String) -> some View {
        HStack(alignment: .top, spacing: Tok.Space.s3) {
            Image(systemName: icon).font(.system(size: t.s(20))).foregroundStyle(t.p.textFaint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
                Text(line).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: t.s(70), alignment: .topLeading)
    }

    var foundState: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s3) {
            if feeds.count > 1 {
                Text("\(feeds.count) feeds on this site").font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textFaint)
            }
            ScrollView {
                VStack(spacing: Tok.Space.s2) {
                    ForEach(Array(feeds.enumerated()), id: \.element.id) { i, f in
                        FoundFeedCard(feed: f, selected: i == selected) { selected = i }
                    }
                }
            }
            .frame(maxHeight: t.s(feeds.count > 1 ? 170 : 92))
            if let f = chosen { preview(f) }
            collectionPills
        }
    }

    func preview(_ f: DiscoveredFeed) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Latest posts", icon: "clock")
            VStack(spacing: 0) {
                let items = Array(f.feed.items.prefix(4).enumerated())
                ForEach(items, id: \.offset) { i, it in
                    HStack(alignment: .firstTextBaseline, spacing: Tok.Space.s2) {
                        Circle().fill(t.p.accent.opacity(0.55)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0.height + 1 }
                        Text(it.title.isEmpty ? "Untitled" : it.title).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text).lineLimit(1)
                        Spacer()
                        if let d = it.published { Text(d.shortRelative).font(t.font(Tok.Typo.rowMeta)).foregroundStyle(t.p.textFaint).monospacedDigit() }
                    }
                    .padding(.horizontal, t.s(12)).padding(.vertical, t.s(7))
                    .overlay(alignment: .bottom) { if i < items.count - 1 { Rectangle().fill(t.p.hairline).frame(height: 0.5).padding(.leading, t.s(25)) } }
                }
            }
            .background(t.p.bg.opacity(t.dark ? 0.5 : 1), in: RoundedRectangle(cornerRadius: t.s(12), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: t.s(12), style: .continuous).strokeBorder(t.p.hairline))
        }
    }

    var collectionPills: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            sectionLabel("Add to", icon: "folder")
            FlowPills(items: model.collections.map { ($0.id, $0.name) }, selected: collectionID) { collectionID = $0 }
        }
    }

    func sectionLabel(_ s: String, icon: String) -> some View {
        Label(s, systemImage: icon).labelStyle(.titleAndIcon)
            .font(t.font(Tok.Typo.small, .semibold)).foregroundStyle(t.p.textMuted)
            .padding(.bottom, Tok.Space.s1)
    }

    func move(_ d: Int) {
        guard phase == .found, !feeds.isEmpty else { return }
        selected = min(max(selected + d, 0), feeds.count - 1)
    }

    func look(force: Bool) async {
        let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { phase = .empty; feeds = []; return }
        // Wait for a pause in typing, and for something address-like.
        if !force {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, q.contains("."), !q.contains(" ") else { return }
        }
        phase = .loading
        do {
            let found = try await model.discoverAll(q)
            guard !Task.isCancelled else { return }
            feeds = found; selected = 0; phase = .found
        } catch {
            guard !Task.isCancelled else { return }
            feeds = []
            let text = "\(error)"
            if text.contains("No feed found") || text.contains("doesn't look like") { phase = .notFound }
            else if text.contains("answered") { phase = .failed("The site answered with an error (\(text.filter(\.isNumber))). Check the address and try again.") }
            else { phase = .failed("Check the address or your connection, then try again.") }
        }
    }

    func subscribe() {
        guard let f = chosen else { return }
        if let id = model.subscribe(f, collectionID: collectionID) {
            model.selection = .feed(id)
            model.detail = .feed(id)
        }
        close()
    }

    func close() { model.addFeedOpen = false; model.addFeedInput = "" }

    /// Screenshots: -LentoAddFeed empty|loading|found|notfound|error.
    func applyDemoState(_ s: String) {
        switch s {
        case "loading": input = "sixcolors.com"; phase = .loading
        case "notfound": input = "example.com/nothing-here"; phase = .notFound
        case "error": input = "unreachable.example"; phase = .failed("Check the address or your connection, then try again.")
        case "found": input = "ravenshelf.com"
        default: break
        }
    }
}

/// One found feed: favicon, title, description, posts a week, Full/Summary and Busy tags.
struct FoundFeedCard: View {
    @Environment(\.theme) var t
    let feed: DiscoveredFeed
    let selected: Bool
    let action: () -> Void
    @State var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: Tok.Space.s3) {
                FeedIcon(iconURL: feed.feed.iconURL, siteURL: feed.feed.siteURL, feedURL: feed.url.absoluteString,
                         title: feed.feed.title, size: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(feed.feed.title.isEmpty ? (feed.url.host ?? "Feed") : feed.feed.title)
                            .font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text).lineLimit(1)
                        tag(feed.sendsFullText ? "Full" : "Summary", strong: feed.sendsFullText)
                        if let n = feed.postsPerWeek, n > 40 { tag("Busy", strong: false) }
                    }
                    if let d = feed.feed.description, !d.isEmpty {
                        Text(d).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).lineLimit(1)
                    }
                    Text(meta).font(t.font(Tok.Typo.rowMeta)).foregroundStyle(t.p.textFaint).lineLimit(1).monospacedDigit()
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: t.s(16))).foregroundStyle(selected ? t.p.accent : t.p.borderStrong)
            }
            .padding(t.s(14))
            .background(selected ? t.p.accentSoft : hover ? t.p.soft : t.p.bg.opacity(t.dark ? 0.5 : 1), in: RoundedRectangle(cornerRadius: t.s(12), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: t.s(12), style: .continuous).strokeBorder(selected ? t.p.accent.opacity(0.55) : t.p.hairline, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    var meta: String {
        var parts: [String] = []
        if let n = feed.postsPerWeek { parts.append(n >= 1 ? "~\(Int(n.rounded())) a week" : "less than one a week") }
        parts.append(feed.url.host.map { $0 + feed.url.path } ?? feed.url.absoluteString)
        return parts.joined(separator: " · ")
    }

    func tag(_ s: String, strong: Bool) -> some View {
        Text(s).font(t.font(Tok.Typo.tiny, .semibold))
            .foregroundStyle(strong ? t.p.accent : t.p.textMuted)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(strong ? t.p.accentSoft : t.p.soft, in: Capsule())
    }
}

/// Pills that wrap onto more lines; the selected one is filled with the accent.
struct FlowPills: View {
    @Environment(\.theme) var t
    let items: [(Int64, String)]
    let selected: Int64
    let pick: (Int64) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.0) { id, name in
                Button { pick(id) } label: {
                    Text(name).font(t.font(Tok.Typo.small, id == selected ? .semibold : .regular))
                        .foregroundStyle(id == selected ? t.p.onAccent : t.p.textMuted)
                        .padding(.horizontal, t.s(11)).frame(height: t.s(26))
                        .background(id == selected ? t.p.accent : t.p.soft, in: Capsule())
                        .overlay(Capsule().strokeBorder(id == selected ? .clear : t.p.hairline))
                }.buttonStyle(.plain)
            }
        }
    }
}
