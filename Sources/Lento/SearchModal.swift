// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import Storage

/// ⌘K search: a small window over the app, like the ⌘P palette. Results come as you type (the
/// library's full-text index); Return opens one, ⌘Return opens its original page, "Show all"
/// puts every result in the list, Esc closes.
struct SearchModal: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    /// Kept on the model so Esc can clear it before closing the window.
    var query: String { get { model.searchDraft } nonmutating set { model.searchDraft = newValue } }
    @State var results: [FeedStore.SearchHit] = []
    /// Look in titles only, or anywhere (titles, text, author, feed).
    @AppStorage("searchTitlesOnly") var titlesOnly = false
    @State var index = 0
    @FocusState var focused: Bool

    var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    var terms: [String] { trimmed.split(separator: " ").map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"*")) } }
    /// Rows the arrows move over: results, or recent searches while the field is empty.
    var rowCount: Int { trimmed.isEmpty ? model.recentSearches.count : results.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Tok.Space.s3) {
                Image(systemName: "magnifyingglass").font(t.icon(15)).foregroundStyle(t.p.textFaint)
                TextField("Search all articles", text: Binding(get: { model.searchDraft }, set: { model.searchDraft = $0 }))
                    .textFieldStyle(.plain).font(t.font(18)).foregroundStyle(t.p.text)
                    .focused($focused)
                    .onKeyPress(.downArrow) { index = min(index + 1, max(rowCount - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(keys: [.return]) { press in
                        choose(index, original: press.modifiers.contains(.command), all: press.modifiers.contains(.shift))
                        return .handled
                    }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: t.s(13))).foregroundStyle(t.p.textFaint)
                    }.buttonStyle(.plain).help("Clear")
                }
            }
            .padding(.horizontal, t.s(20)).padding(.vertical, t.s(18))
            HStack(spacing: Tok.Space.s2) {
                Segmented(options: [(false, "Anywhere"), (true, "In titles")], value: $titlesOnly)
                Spacer()
            }
            .padding(.horizontal, t.s(18)).padding(.bottom, t.s(10))
            Rectangle().fill(t.p.hairline).frame(height: 1)

            if trimmed.isEmpty {
                recents
            } else if results.isEmpty {
                Text("No articles match “\(trimmed)”.").font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textFaint)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, t.s(20)).padding(.vertical, t.s(18))
            } else {
                resultList
                Rectangle().fill(t.p.hairline).frame(height: 1)
                HStack(spacing: Tok.Space.s3) {
                    Button { choose(index, all: true) } label: {
                        Text("Show all results in the list").font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent)
                    }.buttonStyle(.plain).linkCursor()
                    Spacer()
                    Text("↩ Open   ⌘↩ Original   ⇧↩ All in list").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                }
                .padding(.horizontal, t.s(18)).padding(.vertical, t.s(10))
            }
        }
        .frame(width: t.s(Tok.Size.palette + 80))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet))
        .elevation(.sheet, t)
        .onAppear { query = model.search; focused = true }
        .task {
            // The field takes the keys as soon as the window shows, every time it opens.
            for delay in [0, 40, 120] {
                try? await Task.sleep(for: .milliseconds(delay))
                if !focused { focused = true }
            }
        }
        .task(id: "\(titlesOnly) \(trimmed)") {
            index = 0
            guard !trimmed.isEmpty else { results = []; return }
            try? await Task.sleep(for: .milliseconds(60))
            if Task.isCancelled { return }
            // Off the main thread: a big library's index is read while the window stays responsive.
            let store = model.store, q = trimmed, titles = titlesOnly
            let found = await Task.detached(priority: .userInitiated) { store.searchArticles(q, titleOnly: titles) }.value
            if Task.isCancelled { return }
            results = found
        }
    }

    @ViewBuilder var recents: some View {
        if model.recentSearches.isEmpty {
            Text("Search titles, text, authors and feeds of every article you have, read or not. Use \"quotes\" for a phrase.")
                .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, t.s(20)).padding(.vertical, t.s(16))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("Recent searches").padding(.horizontal, t.s(10)).padding(.bottom, t.s(4))
                ForEach(Array(model.recentSearches.enumerated()), id: \.element) { i, s in
                    HStack(spacing: t.s(10)) {
                        Image(systemName: "clock.arrow.circlepath").font(t.icon()).foregroundStyle(t.p.textFaint)
                        Text(s).font(t.font(Tok.Typo.body + 0.5)).foregroundStyle(t.p.text).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, t.s(10)).frame(height: t.s(32))
                    .background(i == index ? t.p.bgActive : Color.clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
                    .contentShape(Rectangle())
                    .onTapGesture { query = s }
                }
            }
            .padding(Tok.Radius.padSurface).padding(.top, t.s(6))
        }
    }

    var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, hit in
                        // Matches found through close words (a typo) come after, under their own label.
                        if hit.similar, i == 0 || !results[i - 1].similar {
                            SectionLabel(i == 0 ? "No exact matches · similar words" : "Similar")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, t.s(10)).padding(.top, t.s(i == 0 ? 2 : 10)).padding(.bottom, t.s(4))
                        }
                        SearchResultRow(article: hit.article, snippet: hit.snippet, feed: model.feed(hit.article.feedID), terms: terms, on: i == index)
                            .contentShape(Rectangle())
                            .onTapGesture { index = i; choose(i) }
                            .id(i)
                    }
                }
                .padding(Tok.Radius.padSurface)
            }
            .onChange(of: index) { _, i in proxy.scrollTo(i) }
        }
        .frame(maxHeight: t.s(400))
    }

    func choose(_ i: Int, original: Bool = false, all: Bool = false) {
        if trimmed.isEmpty {
            if model.recentSearches.indices.contains(i) { query = model.recentSearches[i] }
            return
        }
        model.rememberSearch(trimmed)
        let pick = results.indices.contains(i) ? results[i].article : nil
        if original, let u = pick?.url.flatMap(URL.init(string:)) {
            NSWorkspace.shared.open(u)
            model.searchOpen = false
            return
        }
        // The list shows every result (highlighted) and the chosen one opens beside it.
        if model.readingMode { model.readingMode = false }
        model.search = trimmed
        model.searchOpen = false
        if !all, let pick { DispatchQueue.main.async { model.selectedArticleID = pick.id } }
    }
}

struct SearchResultRow: View {
    @Environment(\.theme) var t
    let article: ArticleSummary
    var snippet: String = ""
    let feed: Feed?
    let terms: [String]
    let on: Bool

    var body: some View {
        HStack(alignment: .top, spacing: t.s(10)) {
            FeedIcon(iconURL: feed?.iconURL, siteURL: feed?.siteURL, feedURL: feed?.url, title: article.feedTitle, size: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(highlighted(article.title.isEmpty ? "Untitled" : article.title, terms: terms, tint: t.p.accentSoft))
                        .font(t.font(Tok.Typo.body + 0.5, .semibold)).foregroundStyle(t.p.text).lineLimit(1)
                    Spacer(minLength: Tok.Space.s3)
                    Text(article.date.shortRelative).font(t.font(Tok.Typo.rowMeta)).foregroundStyle(t.p.textFaint).monospacedDigit()
                }
                Text(article.feedTitle).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
                // Where the words are in the text (the index's own snippet), else the article's opening.
                if snippet.contains("\u{1}") {
                    Text(marked(snippet)).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).lineLimit(2)
                } else if !article.preview.isEmpty {
                    Text(highlighted(article.preview, terms: terms, tint: t.p.accentSoft))
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, t.s(10)).padding(.vertical, t.s(8))
        .background(on ? t.p.bgActive : Color.clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
    }

    /// The snippet with its matched words highlighted (they come between \u{1} and \u{2}).
    func marked(_ s: String) -> AttributedString {
        var out = AttributedString()
        for (i, part) in s.replacingOccurrences(of: "\u{2}", with: "\u{1}").split(separator: "\u{1}", omittingEmptySubsequences: false).enumerated() {
            var a = AttributedString(String(part).replacingOccurrences(of: "\n", with: " "))
            if i % 2 == 1 { a.backgroundColor = t.p.accentSoft; a.foregroundColor = t.p.text }
            out.append(a)
        }
        return out
    }
}

/// The search in the top bar: a magnifying glass, or, while the list shows results, the query
/// with a clear button. Either opens the ⌘K search.
struct SearchButton: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        if model.searching {
            HStack(spacing: 5) {
                Button { model.searchOpen = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: t.s(11)))
                        Text(model.search).font(t.font(Tok.Typo.control)).lineLimit(1).frame(maxWidth: t.s(180), alignment: .leading)
                    }
                    .foregroundStyle(t.p.text)
                }.buttonStyle(.plain).help("Search (⌘K)")
                Button { model.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: t.s(12))).foregroundStyle(t.p.textFaint)
                }.buttonStyle(.plain).help("Clear search (Esc)")
            }
            .padding(.horizontal, t.s(9)).frame(height: t.s(26))
            .background(t.p.text.opacity(0.06), in: Capsule())
        } else {
            ToolIcon(symbol: "magnifyingglass", help: "Search (⌘K)") { model.searchOpen = true }
        }
    }
}
