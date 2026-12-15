// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

struct SmartFeedEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var feed: SmartFeed
    @State var error: String?
    @State var iconPicker = false
    @State var sentence = ""
    @State var drafting = false
    @State var draftNote: String?
    /// Live preview: how many articles the rule matches now.
    @State var matchCount: Int?

    var usedBy: [SmartFeed] { feed.id > 0 ? SmartFeedGraph.usedBy(feed.id, in: model.smartFeeds) : [] }
    var missing: Set<Int64> { SmartFeedGraph.missingReferences(feed.rule, existing: Set(model.smartFeeds.map(\.id))) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s4) {
            HStack(spacing: Tok.Space.s3) {
                Button { iconPicker = true } label: {
                    Image(systemName: feed.icon).font(t.icon(17)).foregroundStyle(t.p.textMuted)
                        .frame(width: t.s(Tok.Size.iconButton + 6), height: t.s(Tok.Size.iconButton + 6))
                        .background(t.p.sunken, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $iconPicker) { IconPicker(onPick: { feed.icon = $0; iconPicker = false }, current: feed.icon) }
                TextField("Name", text: $feed.name).textFieldStyle(.plain).font(t.serif(22, .bold)).foregroundStyle(t.p.text)
            }

            if model.aiReady {
                // Describe a rule: AI fills the sheet below; nothing is saved until Create.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: Tok.Space.s2) {
                        Image(systemName: "sparkle").font(.system(size: t.s(11), weight: .semibold)).foregroundStyle(t.p.accent)
                        TextField("Describe it: “Swift posts from my Mac blogs, not Hacker News”", text: $sentence)
                            .textFieldStyle(.plain).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.text)
                            .onSubmit { Task { await draft() } }
                        if drafting { ProgressView().controlSize(.small) }
                        else {
                            Button("Fill In") { Task { await draft() } }
                                .buttonStyle(.plain).font(t.font(Tok.Typo.control, .medium)).foregroundStyle(t.p.accent)
                                .disabled(sentence.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(.horizontal, t.s(12)).frame(height: t.s(36))
                    .background(t.p.accent.opacity(t.dark ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: t.s(10), style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: t.s(10), style: .continuous).strokeBorder(t.p.accent.opacity(0.14)))
                    if let draftNote {
                        Text(draftNote).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                    }
                }
            }

            HStack {
                Text("Start from").font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                Picker("", selection: $feed.rule.base) {
                    Text("All articles").tag(SmartRule.Base.all)
                    Section("Smart Feeds") {
                        ForEach(model.smartFeeds.filter { $0.id != feed.id }) { Text($0.name).tag(SmartRule.Base.smartFeed($0.id)) }
                    }
                    Section("Collections") {
                        ForEach(model.collections) { Text($0.name).tag(SmartRule.Base.collection($0.id)) }
                    }
                    Section("Tags") {
                        ForEach(model.tags) { Text("# " + $0.name).tag(SmartRule.Base.tag($0.id)) }
                    }
                }
                .labelsHidden().frame(width: 240)
                Spacer()
            }

            ScrollView {
                GroupEditor(group: $feed.rule.root, depth: 0, selfID: feed.id)
                    .padding(Tok.Space.s3)
            }
            .frame(minHeight: 96, maxHeight: 380)
            .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))

            HStack(spacing: Tok.Space.s4) {
                Toggle("Include read articles", isOn: $feed.rule.includeRead)
                Picker("Sort", selection: $feed.rule.oldestFirst) {
                    Text("Newest first").tag(false); Text("Oldest first").tag(true)
                }.frame(width: 190)
                Toggle("Notify on new matches", isOn: $feed.notify)
            }
            .font(t.font(Tok.Typo.control))

            if !missing.isEmpty {
                HStack {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(t.p.gold)
                    Text("This feed refers to a smart feed that was deleted; that condition matches nothing.").font(t.font(Tok.Typo.small))
                    Spacer()
                    Button("Remove reference") { for id in missing { feed.rule.removeReferences(to: id) } }
                }
            }
            if !usedBy.isEmpty {
                Text("Used by: " + usedBy.map(\.name).joined(separator: ", ")).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
            if let error { Text(error).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.danger) }

            HStack {
                if let n = matchCount {
                    Text(n == 1 ? "Matches 1 article" : "Matches \(n.formatted()) articles")
                        .font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted).monospacedDigit()
                        .padding(.trailing, Tok.Space.s3)
                }
                if feed.id > 0 {
                    PillButton(title: "Delete", danger: true) { model.deleteSmartFeed(feed.id); model.smartEditor = nil }
                }
                Spacer()
                PillButton(title: "Cancel") { model.smartEditor = nil }
                PillButton(title: feed.id > 0 ? "Save" : "Create", primary: true) {
                    let name = feed.name.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { error = "Give it a name."; return }
                    feed.name = name
                    if let e = model.saveSmartFeed(feed) { error = e } else { model.smartEditor = nil }
                }
            }
        }
        .padding(Tok.Space.s5)
        .frame(width: 720)
        .task { if let s = Launch.string("LentoDescribe") { sentence = s; await draft() } }
        .task(id: feed.rule) {
            // Count after typing settles, off the main thread.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let store = model.store, rule = feed.rule
            let n = await Task.detached(priority: .userInitiated) { store.count(.smart(rule)) }.value
            if !Task.isCancelled { matchCount = n }
        }
        .background(t.p.bg)
    }
}

extension SmartFeedEditor {
    func draft() async {
        let s = sentence.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !drafting else { return }
        drafting = true; draftNote = nil
        defer { drafting = false }
        switch await model.draftSmartRule(s) {
        case .draft(let d):
            feed.rule.root = d.rule.root
            feed.rule.includeRead = d.rule.includeRead
            if feed.name.trimmingCharacters(in: .whitespaces).isEmpty || feed.id == 0 { feed.name = d.name }
            draftNote = "Filled in by \(model.prefs.aiConfig?.model ?? "AI"). Check the rule, then \(feed.id > 0 ? "save" : "create") it."
                + (d.unknown.isEmpty ? "" : " Not in your library, left out: \(d.unknown.joined(separator: ", ")).")
        case .failed(let why):
            draftNote = why
        }
    }
}

struct GroupEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @Binding var group: SmartGroup
    let depth: Int
    let selfID: Int64
    var onRemove: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Match").font(t.font(Tok.Typo.control))
                Picker("", selection: $group.match) {
                    Text("all").tag(SmartGroup.Match.all)
                    Text("any").tag(SmartGroup.Match.any)
                }.labelsHidden().fixedSize()
                Text("of the following").font(t.font(Tok.Typo.control))
                Spacer()
                Button { group.items.append(.condition(SmartCondition())) } label: { Image(systemName: "plus") }
                    .help("Add condition")
                Button { group.items.append(.group(SmartGroup(match: .any, items: [.condition(SmartCondition())]))) } label: {
                    Image(systemName: "ellipsis.rectangle")
                }.help("Add nested group")
                if let onRemove { Button(action: onRemove) { Image(systemName: "minus") }.help("Remove group") }
            }
            ForEach(group.items) { item in
                let idx = group.items.firstIndex { $0.id == item.id }!
                switch item {
                case .condition:
                    ConditionEditor(condition: Binding(
                        get: { if case .condition(let c) = group.items[safe: idx] { return c }; return SmartCondition() },
                        set: { group.items[idx] = .condition($0) }), selfID: selfID) {
                        group.items.removeAll { $0.id == item.id }
                    }
                case .group:
                    GroupEditor(group: Binding(
                        get: { if case .group(let g) = group.items[safe: idx] { return g }; return SmartGroup() },
                        set: { group.items[idx] = .group($0) }), depth: depth + 1, selfID: selfID) {
                        group.items.removeAll { $0.id == item.id }
                    }
                    .padding(t.s(10))
                    .background(t.p.soft, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
                }
            }
            if group.items.isEmpty {
                Text("No conditions: matches everything.").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
        }
    }
}

struct ConditionEditor: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @Binding var condition: SmartCondition
    let selfID: Int64
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Picker("", selection: Binding(get: { condition.field }, set: { f in
                condition.field = f
                if !f.ops.contains(condition.op) { condition.op = f.ops[0] }
                condition.refID = nil
            })) {
                ForEach(SmartCondition.Field.offered, id: \.self) { Text($0.label).tag($0) }
            }.labelsHidden().frame(width: 140)

            Picker("", selection: $condition.op) {
                ForEach(condition.field.ops, id: \.self) { Text($0.label).tag($0) }
            }.labelsHidden().frame(width: 172)

            value
            Spacer(minLength: 0)
            Button(action: onRemove) { Image(systemName: "minus.circle") }.buttonStyle(.plain).foregroundStyle(t.p.textMuted)
        }
    }

    var placeholder: String {
        switch condition.op {
        case .containsWord, .notContainsWord: "word, or phrase, other phrase"
        case .matches: "pattern"
        default: "text"
        }
    }

    @ViewBuilder var value: some View {
        switch condition.field {
        case .anyText, .title, .body, .author, .link, .ai:
            TextField(placeholder, text: $condition.text).textFieldStyle(.roundedBorder)
                .help(condition.op == .containsWord || condition.op == .notContainsWord
                      ? "Whole words only: “AI” doesn't match “Air”. Separate alternatives with commas; several words are a phrase."
                      : condition.op == .matches ? "A regular expression, e.g. \\bAI\\b|LLMs?" : "Any part of a word.")
                .overlay(alignment: .trailing) {
                    if condition.op == .matches, TextMatcher.patternError(condition.text) != nil {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).padding(.trailing, 6)
                            .help(TextMatcher.patternError(condition.text) ?? "")
                    }
                }
            if condition.op.takesCase {
                Button { condition.matchCase.toggle() } label: {
                    Text("Aa").font(t.font(Tok.Typo.small).weight(.semibold))
                        .foregroundStyle(condition.matchCase ? t.p.accent : t.p.textFaint)
                        .frame(width: t.s(30), height: t.s(22))
                        .background(condition.matchCase ? t.p.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(condition.matchCase ? t.p.accent.opacity(0.5) : t.p.hairline))
                }
                .buttonStyle(.plain)
                .help(condition.matchCase ? "Match case is on: “AI” doesn't match “ai”" : "Match case")
                .accessibilityLabel("Match case").accessibilityValue(condition.matchCase ? "on" : "off")
            }
        case .feed:
            refPicker(model.feeds.map { ($0.id, $0.displayTitle) })
        case .collection:
            refPicker(model.collections.map { ($0.id, $0.name) })
        case .tag:
            refPicker(model.tags.map { ($0.id, "# " + $0.name) })
        case .smartFeed:
            refPicker(model.smartFeeds.filter { $0.id != selfID }.map { ($0.id, $0.name) })
        case .published:
            if condition.op == .between {
                DatePicker("", selection: Binding(get: { condition.from ?? Date().addingTimeInterval(-7 * 86_400) }, set: { condition.from = $0 }),
                           displayedComponents: .date).labelsHidden()
                Text("and").font(t.font(Tok.Typo.small))
                DatePicker("", selection: Binding(get: { condition.to ?? Date() }, set: { condition.to = $0 }),
                           displayedComponents: .date).labelsHidden()
            } else {
                TextField("", value: $condition.number, format: .number).textFieldStyle(.roundedBorder).frame(width: 60)
                Text("days").font(t.font(Tok.Typo.small))
            }
        case .readingTime:
            TextField("", value: $condition.number, format: .number).textFieldStyle(.roundedBorder).frame(width: 60)
            Text("minutes").font(t.font(Tok.Typo.small))
        case .unread, .starred, .tagged, .audio:
            EmptyView()
        }
    }

    func refPicker(_ options: [(Int64, String)]) -> some View {
        Picker("", selection: Binding(get: { condition.refID ?? -1 }, set: { condition.refID = $0 < 0 ? nil : $0 })) {
            Text("Choose…").tag(Int64(-1))
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }.labelsHidden().frame(minWidth: 160)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
