// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// Muted words for every feed (`feedID` nil) or one: the list as quiet chips, and one line to add.
struct MuteEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    var feedID: Int64? = nil
    @State var term = ""
    @State var field: MuteRule.Field = .anywhere
    @State var mode: MuteRule.Mode = .word
    @State var matchCase = false
    @State var wouldHide: Int?

    var draft: MuteRule { MuteRule(term: term, field: field, feedID: feedID, mode: mode, matchCase: matchCase) }
    var badPattern: String? { mode == .pattern ? TextMatcher.patternError(term.trimmingCharacters(in: .whitespaces)) : nil }

    var rules: [MuteRule] { model.mutes.filter { $0.feedID == feedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            HStack(spacing: Tok.Space.s2) {
                TextField(feedID == nil ? "A word, name or link to hide" : "Hide from this feed…", text: $term)
                    .textFieldStyle(.plain).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text)
                    .padding(.horizontal, Tok.Space.s2).frame(height: t.s(Tok.Size.smallButton))
                    .background(t.p.bg, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(t.p.border))
                    .onSubmit(add)
                Picker("", selection: $field) {
                    ForEach(MuteRule.Field.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
                Picker("", selection: $mode) {
                    Text("contains word").tag(MuteRule.Mode.word)
                    Text("contains text").tag(MuteRule.Mode.text)
                    Text("begins with").tag(MuteRule.Mode.beginsWith)
                    Text("is").tag(MuteRule.Mode.exact)
                    Text("matches pattern").tag(MuteRule.Mode.pattern)
                }
                .labelsHidden().fixedSize()
                Button { matchCase.toggle() } label: {
                    Text("Aa").font(t.font(Tok.Typo.small, .semibold))
                        .foregroundStyle(matchCase ? Color.white : t.p.textMuted)
                        .frame(width: t.s(26), height: t.s(Tok.Size.smallButton))
                        .background(matchCase ? t.p.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(matchCase ? Color.clear : t.p.hairline))
                }
                .buttonStyle(.plain).help(matchCase ? "Match case: on" : "Match case: off")
                .accessibilityLabel("Match case").accessibilityValue(matchCase ? "On" : "Off")
                PillButton(title: "Mute", quiet: true, action: add)
                    .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || badPattern != nil)
            }
            if let badPattern {
                Text(badPattern).font(t.font(Tok.Typo.small)).foregroundStyle(.orange)
            } else if let wouldHide, !term.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(wouldHide == 0 ? "Hides no articles right now." : wouldHide == 1 ? "Hides 1 article." : "Hides \(wouldHide) articles.")
                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            } else if mode == .word {
                Text("Whole words only: “AI” hides “AI”, not “Air”. Commas for several: AI, crypto.")
                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
            if !rules.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(rules) { r in chip(r) }
                }
            }
        }
        .task(id: "\(term)|\(field.rawValue)|\(mode.rawValue)|\(matchCase)") {
            let rule = draft
            guard !rule.cleanTerm.isEmpty, badPattern == nil else { wouldHide = nil; return }
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
            let store = model.store
            let n = await Task.detached { store.countMatching(rule) }.value
            if !Task.isCancelled { wouldHide = n }
        }
    }

    func chip(_ r: MuteRule) -> some View {
        HStack(spacing: 5) {
            if r.field != .anywhere {
                Text(r.field.label.lowercased()).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
            Text(r.mode.label + (r.matchCase ? " · Aa" : "")).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            Text(r.term).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.text)
            Button { model.deleteMute(r.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(t.p.textFaint)
            }
            .buttonStyle(.plain).help("Stop muting “\(r.term)”")
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(t.p.soft, in: Capsule())
        .overlay(Capsule().strokeBorder(t.p.border.opacity(0.7)))
    }

    func add() {
        let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard badPattern == nil else { return }
        model.addMute(MuteRule(term: clean, field: field, feedID: feedID, mode: mode, matchCase: matchCase))
        term = ""
    }
}

/// A small copy button that says "Copied" for a moment.
struct CopyButton: View {
    @Environment(\.theme) var t
    let value: String
    @State var done = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)
            done = true
            Task { try? await Task.sleep(for: .seconds(1.2)); done = false }
        } label: {
            Text(done ? "Copied" : "Copy").font(t.font(Tok.Typo.small, .medium))
                .foregroundStyle(done ? t.p.textFaint : t.p.accent)
        }
        .buttonStyle(.plain).linkCursor().help("Copy to the clipboard")
    }
}

/// "Also in BBC News, The Guardian": the same story from other feeds, folded into this row of the list.
/// Each name opens that feed's copy in place.
struct AlsoIn: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article

    var others: [ArticleSummary] {
        guard let lead = model.selectedArticleID, let copies = model.storyCopies[lead], !copies.isEmpty,
              let first = model.articles.first(where: { $0.id == lead }) else { return [] }
        return ([first] + copies).filter { $0.id != article.id }
    }

    var body: some View {
        let list = others
        if !list.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "square.on.square").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.textFaint)
                Text("Also in").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                ForEach(Array(list.prefix(4).enumerated()), id: \.element.id) { i, a in
                    Button { model.openCopy(a) } label: {
                        Text(model.feed(a.feedID)?.displayTitle ?? a.feedTitle).font(t.font(Tok.Typo.small, .medium))
                            .foregroundStyle(t.p.textMuted).lineLimit(1)
                    }
                    .buttonStyle(.plain).linkCursor().help(a.title)
                    if i < min(list.count, 4) - 1 { Text("·").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint) }
                }
                if list.count > 4 { Text("+\(list.count - 4)").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint) }
            }
        }
    }
}
