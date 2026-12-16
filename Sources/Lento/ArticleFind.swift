// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import WebKit
import ReaderCore

/// Find in the open article (⌘F): every match highlighted, the current one stronger and in view.
/// Its own object, so typing in the find bar redraws only what shows matches.
@MainActor @Observable
final class ArticleFind {
    static let shared = ArticleFind()

    var isOpen = false
    var query = ""
    /// The match shown, counted from 0 through the article in reading order.
    var current = 0
    private(set) var total = 0
    /// No exact match: the matches are words close to the search (typos, other endings).
    private(set) var fuzzy = false
    /// Bumped when a new search has counted its matches: the first one is scrolled into view.
    private(set) var revealToken = 0
    /// Bumped to put the cursor in the find field.
    private(set) var focusToken = 0
    /// For the original page (Web view): whether the last search found anything.
    private(set) var webFound: Bool?

    /// Where each match is: the block it's in (its position in the article), or nil for the title.
    private(set) var places: [Int?] = []
    /// The number of the first match in each piece of text ("t" the title, "12" a block, "12.1.0" a table cell).
    private(set) var bases: [String: Int] = [:]
    private var counted: (article: Int64, query: String, blocks: Int)?

    weak var webView: WKWebView?

    func open(with text: String? = nil) {
        if let text, !text.isEmpty { query = text }
        isOpen = true
        focusToken += 1
        if webView != nil { findInWeb(backwards: false) }
    }

    func close() {
        isOpen = false
        webView?.evaluateJavaScript("window.getSelection().removeAllRanges()")
    }

    /// The active phrase: nothing is highlighted while the bar is closed.
    var phrase: String { isOpen ? query.trimmingCharacters(in: .whitespacesAndNewlines) : "" }

    func next() { step(1) }
    func previous() { step(-1) }

    private func step(_ by: Int) {
        if webView != nil { findInWeb(backwards: by < 0); return }
        guard total > 0 else { return }
        current = (current + by + total) % total
    }

    /// Count the matches in the article's text, in the order it's shown.
    func recount(article: Int64, title: String, blocks: [(Int, ContentBlock)]) {
        let q = phrase
        if let c = counted, c.article == article, c.query == q, c.blocks == blocks.count { return }
        let keepPlace = counted?.article == article
        counted = (article, q, blocks.count)
        var places: [Int?] = [], bases: [String: Int] = [:]
        var loose = false
        func add(_ key: String, _ text: String, _ place: Int?) {
            bases[key] = places.count
            places += Array(repeating: place, count: TextFind.count(of: q, in: text, fuzzy: loose))
        }
        // Exact matches when there are any; otherwise words close to the search.
        for pass in [false, true] where !q.isEmpty && places.isEmpty {
            loose = pass; bases = [:]
            add("t", title, nil)
            for (pos, b) in blocks {
                switch b {
                case .heading(let s, _), .paragraph(let s), .quote(let s), .listItem(let s, _), .caption(let s):
                    add("\(pos)", s.plain, pos)
                case .code(let s):
                    add("\(pos)", s, pos)
                case .table(let rows, _):
                    for (r, row) in rows.enumerated() { for (c, cell) in row.enumerated() { add("\(pos).\(r).\(c)", cell.plain, pos) } }
                default: break
                }
            }
        }
        self.places = places; self.bases = bases; total = places.count; fuzzy = loose && total > 0
        if !keepPlace || current >= total { current = 0 }
        if total > 0 { revealToken += 1 }
    }

    /// The text with its matches marked: a soft highlight, the current one stronger.
    func marked(_ text: AttributedString, key: String, soft: Color, strong: Color) -> AttributedString {
        let q = phrase
        guard !q.isEmpty, let base = bases[key] else { return text }
        let found = TextFind.ranges(of: q, in: text, fuzzy: fuzzy)
        guard !found.isEmpty else { return text }
        var out = text
        // Close matches get a lighter mark than exact ones.
        let light = fuzzy ? 0.6 : 1.0
        for (i, r) in found.enumerated() { out[r].backgroundColor = (base + i == current ? strong : soft).opacity(light) }
        return out
    }

    func marked(_ text: String, key: String, soft: Color, strong: Color) -> AttributedString {
        marked(AttributedString(text), key: key, soft: soft, strong: strong)
    }

    // MARK: The original page

    private func findInWeb(backwards: Bool) {
        guard let web = webView else { return }
        let q = phrase
        guard !q.isEmpty else { webFound = nil; return }
        let c = WKFindConfiguration()
        c.backwards = backwards; c.caseSensitive = false; c.wraps = true
        web.find(q, configuration: c) { [weak self] r in
            MainActor.assumeIsolated { self?.webFound = r.matchFound }
        }
    }

    func queryChanged() {
        if webView != nil { findInWeb(backwards: false) }
    }

    /// The text selected in the reader or the page, for "Use Selection for Find" (⌘E).
    func useSelection() {
        if let web = webView {
            web.evaluateJavaScript("window.getSelection().toString()") { [weak self] v, _ in
                MainActor.assumeIsolated {
                    if let s = v as? String, !s.isEmpty { self?.query = String(s.prefix(200)); self?.open() }
                }
            }
            return
        }
        let r = NSApp.keyWindow?.firstResponder
        var picked: String?
        if let tv = r as? NSTextView, tv.selectedRange().length > 0 {
            picked = (tv.string as NSString).substring(with: tv.selectedRange())
        } else if let c = r as? NSTextInputClient, let range = Optional(c.selectedRange()), range.length > 0, range.location != NSNotFound {
            picked = c.attributedSubstring(forProposedRange: range, actualRange: nil)?.string
        }
        if let s = picked?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { query = String(s.prefix(200)) }
        open()
    }
}

/// The slim bar at the top of the reader: the phrase, "3 of 12", previous and next, Done.
struct FindBar: View {
    @Environment(\.theme) var t
    @Bindable var find = ArticleFind.shared
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Tok.Space.s2) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(t.icon(13)).foregroundStyle(t.p.textFaint)
                TextField("Find in article", text: $find.query)
                    .textFieldStyle(.plain).font(t.font(15))
                    .focused($focused)
                    .onSubmit { find.next() }
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        find.previous(); return .handled
                    }
                    .onKeyPress(.escape) { find.close(); return .handled }
                    .onChange(of: find.query) { find.queryChanged() }
                if !find.phrase.isEmpty {
                    Text(status).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).monospacedDigit().fixedSize()
                }
            }
            .padding(.horizontal, t.s(10)).frame(height: t.s(32))
            .frame(maxWidth: t.s(560))
            .background(t.p.soft, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
            Button { find.previous() } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.plain).help("Previous (⇧⌘G)").disabled(find.phrase.isEmpty)
            Button { find.next() } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.plain).help("Next (⌘G)").disabled(find.phrase.isEmpty)
            Button("Done") { find.close() }.buttonStyle(.plain).foregroundStyle(t.p.textMuted).help("Close (Esc)")
        }
        .font(t.icon(Tok.Icon.small))
        .foregroundStyle(t.p.textMuted)
        .padding(.horizontal, Tok.Space.s4).padding(.vertical, Tok.Space.s2)
        .background(t.p.bg)
        .overlay(alignment: .bottom) { Rectangle().fill(t.p.border).frame(height: 1) }
        .task(id: find.focusToken) {
            // ⌘F always puts the cursor in the field, the text selected, whatever had the keys
            // (the list, the reader's text): tried again a moment later if the window kept them.
            for delay in [0, 40, 120, 250] {
                try? await Task.sleep(for: .milliseconds(delay))
                focused = true
                try? await Task.sleep(for: .milliseconds(10))
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor {
                    editor.selectAll(nil)
                    break
                }
            }
        }
    }

    var status: String {
        if find.webView != nil { return find.webFound == false ? "Not found" : "" }
        if find.total == 0 { return "Not found" }
        return "\(find.current + 1) of \(find.total)" + (find.fuzzy ? " similar" : "")
    }
}

/// Counts the matches as the phrase or the article changes, and keeps the current one in view.
struct FindFollower: View {
    let proxy: ScrollViewProxy
    let article: Article
    let blocks: [(Int, ContentBlock)]
    @State private var find = ArticleFind.shared

    var body: some View {
        Color.clear
            .onAppear {
                find.recount(article: article.id, title: article.title, blocks: blocks)
                if find.total > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { reveal() } }
            }
            .onChange(of: find.phrase) { find.recount(article: article.id, title: article.title, blocks: blocks) }
            // After the marks are drawn, so the first match scrolls into view too.
            .onChange(of: find.revealToken) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { reveal() } }
            .onChange(of: article.id) { find.recount(article: article.id, title: article.title, blocks: blocks) }
            .onChange(of: blocks.count) { find.recount(article: article.id, title: article.title, blocks: blocks) }
            .onChange(of: find.current) { reveal() }
    }

    func reveal() {
        guard find.total > 0, find.current < find.places.count else { return }
        if let pos = find.places[find.current] {
            withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(ListenAnchor(block: pos), anchor: UnitPoint(x: 0.5, y: 0.3)) }
        } else {
            ReaderScroller.shared.scroll(.top)
        }
    }
}
