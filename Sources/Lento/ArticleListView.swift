// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// The second column (`.ps-pane`): title and meta, search, scope, then article rows.
struct ArticleListView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var showsScope: Bool {
        if case .window = model.selection { return false }
        if model.selection == .brief { return false }
        return !model.showsCalendar
    }

    var meta: String {
        var parts: [String] = []
        let unread = model.articles.reduce(0) { $0 + ($1.read ? 0 : 1) }
        parts.append(unread == 0 ? "All read" : "\(unread) unread")
        if model.showsCalendar {
            parts.insert(model.calendarDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), at: 0)
        } else if case .window = model.selection {} else if model.scope != .all { parts.append(model.scope.label) }
        if model.prefs.unreadOnly { parts.append("Unread") }
        parts.append(model.usingPriority ? (model.ranking ? "Ranking…" : "Priority") : model.prefs.sortOldestFirst ? "Oldest first" : "Newest first")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            ListBar()
            VStack(alignment: .leading, spacing: t.s(10)) {
                Text(model.searching ? "\(model.articles.count) result\(model.articles.count == 1 ? "" : "s") in all articles" : meta)
                    .font(t.font(Tok.Typo.paneMeta)).foregroundStyle(t.p.textFaint).monospacedDigit()
                    .padding(.top, -t.s(12))
                    // Under the title, which moves right of the window buttons when the sidebar is away.
                    .padding(.leading, model.sidebarShown ? 0 : 62 + t.s(Tok.Size.smallButton) + Tok.Space.s2 * 2)
                if model.searching {
                    Button("Save as Smart Feed") { model.smartEditor = SmartFeed(id: 0, name: model.search, icon: SidebarIcons.smart,
                                                                  rule: .search(model.search), notify: false) }
                        .buttonStyle(.plain).font(t.font(Tok.Typo.small, .semibold)).foregroundStyle(t.p.accent).linkCursor()
                }
                if showsScope && !model.searching { ScopeBar(scope: $model.scope) }
            }
            .padding(.horizontal, t.s(14)).padding(.bottom, Tok.Space.s3)

            if model.showsCalendar && !model.searching { CalendarPanel() }

            if model.articles.isEmpty && model.showsCalendar && !model.searching {
                Text("Nothing published on this day.").font(t.font(Tok.Typo.emptyLine)).foregroundStyle(t.p.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, Tok.Space.s4)
            } else if model.articles.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.articles.enumerated()), id: \.element.id) { i, a in
                                let sel = model.selectedArticleID == a.id
                                ArticleRow(article: a, selected: sel).id(a.id)
                                    .onTapGesture { model.selectedArticleID = a.id; model.readerFocused = false }
                                    .overlay(alignment: .bottom) {
                                        // Thin separators, hidden next to the selected row.
                                        if i < model.articles.count - 1, !sel, model.articles[i + 1].id != model.selectedArticleID {
                                            Rectangle().fill(t.p.hairline).frame(height: 0.5).padding(.horizontal, t.s(Tok.Space.s3))
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, t.s(10)).padding(.bottom, t.s(14))
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: model.selectedArticleID) { _, id in
                        if let id { withAnimation(Tok.Motion.out(Tok.Motion.quick)) { proxy.scrollTo(id) } }
                    }
                }
            }
        }
        .background(t.p.bg)
    }

    var title: some View {
        Text(model.selectionTitle).font(t.font(Tok.Typo.paneTitle, .bold)).tracking(-0.01 * t.s(Tok.Typo.paneTitle))
            .foregroundStyle(t.p.text).lineLimit(1)
    }

    @ViewBuilder var emptyState: some View {
        if model.feeds.isEmpty {
            EmptyState(icon: "dot.radiowaves.up.forward", title: "No feeds yet", line: "Add a site or import an OPML file to start reading.",
                       button: "Add Feed…") { model.addFeedOpen = true }
        } else if !model.search.isEmpty {
            EmptyState(icon: "magnifyingglass", title: "No matches", line: "Nothing in your library matches “\(model.search)”.")
        } else if case .window = model.selection {
            VStack(spacing: Tok.Space.s3) {
                LogoMark().frame(width: t.s(28), height: t.s(24)).foregroundStyle(t.p.borderStrong)
                Text("All caught up").font(t.font(Tok.Typo.emptyTitle, .semibold)).foregroundStyle(t.p.text).padding(.top, Tok.Space.s1)
                Text("Nothing new \(model.selectionTitle == "Today" ? "today" : "in this period"). New articles land here as feeds refresh.")
                    .font(t.font(Tok.Typo.emptyLine)).foregroundStyle(t.p.textMuted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: 260).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            EmptyState(icon: "tray", title: "Nothing here", line: model.scope == .all ? "No articles yet." : "No articles in this period.")
        }
    }
}

/// A compact row: favicon, feed and date; a one- or two-line title; a one-line preview; and a
/// small square picture on the right when the article has one. Unread is a small accent dot.
struct ArticleRow: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: ArticleSummary
    var selected = false
    @State var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: t.s(10)) {
            VStack(alignment: .leading, spacing: t.s(1.5)) {
                HStack(spacing: 5) {
                    HStack(spacing: 5) {
                        if let f = model.feed(article.feedID) {
                            FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 12)
                        } else if model.isBrief(article) {
                            Image(systemName: "sparkle").font(.system(size: t.s(10), weight: .semibold)).foregroundStyle(t.p.accent)
                                .frame(width: 12, height: 12)
                        }
                        Text(article.feedTitle).font(t.font(Tok.Typo.rowMeta - 0.5)).foregroundStyle(t.p.textFaint).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.openFeed(article.feedID) }
                    .linkCursor()
                    .help("Open \(article.feedTitle)")
                    if let n = model.storyCopies[article.id]?.count, n > 0 {
                        Text("+\(n)").font(t.font(Tok.Typo.rowMeta - 1.5, .medium)).foregroundStyle(t.p.textFaint)
                            .padding(.horizontal, 4).background(t.p.soft, in: Capsule())
                            .help(n == 1 ? "1 other feed has this story" : "\(n) other feeds have this story")
                    }
                    if article.starred { Image(systemName: "star.fill").font(t.icon(Tok.Icon.small - 3)).foregroundStyle(t.p.gold) }
                    Spacer(minLength: Tok.Space.s1)
                    Text(article.date.shortRelative).font(t.font(Tok.Typo.rowMeta - 0.5)).foregroundStyle(t.p.textFaint).monospacedDigit()
                }
                Text(model.searching ? highlighted(article.title.isEmpty ? "Untitled" : article.title, terms: model.searchTerms, tint: t.p.accentSoft)
                                     : AttributedString(article.title.isEmpty ? "Untitled" : article.title))
                    .font(t.font(Tok.Typo.rowTitle - 1.5, article.read ? .medium : .semibold))
                    .foregroundStyle(article.read && !selected ? t.p.textMuted : t.p.text)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .overlay(alignment: .topLeading) {
                        if !article.read {
                            Circle().fill(t.p.accent).frame(width: t.s(6), height: t.s(6))
                                .offset(x: -t.s(10), y: t.s(Tok.Typo.rowTitle - 1.5) * 0.42)
                        }
                    }
                if model.usingPriority, !article.read, let r = model.priority[article.id], !r.reason.isEmpty {
                    // Why it ranks here: a small chip with the AI mark.
                    HStack(spacing: 3) {
                        Image(systemName: "sparkle").font(.system(size: t.s(8), weight: .semibold))
                        Text(r.reason).lineLimit(1)
                    }
                    .font(t.font(Tok.Typo.rowMeta - 1.5, .medium)).foregroundStyle(t.p.textMuted)
                    .padding(.horizontal, t.s(6)).padding(.vertical, t.s(1.5))
                    .background(t.p.soft, in: Capsule())
                    .padding(.vertical, t.s(1.5))
                }
                if model.prefs.showPreviews, !article.preview.isEmpty {
                    Text(model.searching ? highlighted(article.preview, terms: model.searchTerms, tint: t.p.accentSoft) : AttributedString(article.preview)).font(t.font(Tok.Typo.rowExcerpt - 0.5)).foregroundStyle(t.p.textFaint).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.prefs.showThumbnails, model.prefs.showImages, let u = article.imageURL {
                ThumbnailView(url: u, size: t.s(36)).padding(.top, t.s(15))
            }
        }
        .padding(.vertical, t.s(6)).padding(.leading, t.s(18)).padding(.trailing, t.s(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        // Selected: a soft accent card with a hairline edge; hover: the same shape, fainter.
        .background {
            RoundedRectangle(cornerRadius: t.s(10), style: .continuous)
                // Softer while the article has the keyboard, so it's clear which side ↑/↓ act on.
                .fill(selected ? t.p.accent.opacity((t.dark ? 0.2 : 0.1) * (model.readerFocused ? 0.5 : 1)) : hover ? t.p.soft : .clear)
                .overlay(RoundedRectangle(cornerRadius: t.s(10), style: .continuous)
                    .strokeBorder(selected ? t.p.accent.opacity((t.dark ? 0.4 : 0.28) * (model.readerFocused ? 0.45 : 1)) : .clear, lineWidth: 1))
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Tok.Motion.out(Tok.Motion.quick)) { hover = h } }
        .contextMenu {
            Button(article.read ? "Mark as Unread" : "Mark as Read") {
                try? model.store.setRead(article.id, !article.read); model.reloadArticles()
            }
            Button(article.starred ? "Unstar" : "Star") {
                try? model.store.setStarred(article.id, !article.starred); model.reloadArticles()
            }
            Divider()
            Button("Open Feed Page") { model.openFeed(article.feedID) }
            if let u = article.url.flatMap(URL.init(string:)) { Button("Open in Browser") { NSWorkspace.shared.open(u) } }
            Divider()
            Button("Delete Article") { model.deleteArticles([article.id]) }
        }
    }
}
