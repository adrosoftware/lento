// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// What the collection sheet is for: a new collection (maybe inside another), or editing one.
enum CollectionSheetMode: Equatable {
    case new(parent: Int64?)
    case edit(Int64)
}

/// New Collection / Edit Collection: a name, an icon, and feeds to put in it. Nothing is created
/// until Create; Esc or Cancel leaves the library as it was.
struct CollectionSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let mode: CollectionSheetMode
    @State var name = ""
    @State var icon = "folder"
    @State var picked: Set<Int64> = []
    @State var filter = ""
    @FocusState var nameFocused: Bool

    var editing: FeedCollection? {
        if case .edit(let id) = mode { return model.collections.first { $0.id == id } }
        return nil
    }
    var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    var feeds: [Feed] {
        let q = filter.lowercased().trimmingCharacters(in: .whitespaces)
        let all = model.feeds.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        return q.isEmpty ? all : all.filter { $0.displayTitle.lowercased().contains(q) || $0.url.lowercased().contains(q) }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea().onTapGesture { close() }
            card
        }
        .onExitCommand { close() }
        .onAppear {
            if let c = editing {
                name = c.name; icon = c.icon
                picked = Set(model.feeds.filter { $0.collectionID == c.id }.map(\.id))
            }
        }
        .task {
            for delay in [0, 40, 120] {
                try? await Task.sleep(for: .milliseconds(delay))
                if !nameFocused { nameFocused = true }
            }
        }
    }

    var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(editing == nil ? "New Collection" : "Edit Collection").font(t.font(18, .semibold)).foregroundStyle(t.p.text)
                Spacer()
                PlainIconButton(symbol: "xmark", help: "Cancel (Esc)") { close() }
            }
            .padding(.horizontal, t.s(24)).padding(.top, t.s(20)).padding(.bottom, Tok.Space.s3)

            VStack(alignment: .leading, spacing: Tok.Space.s4) {
                HStack(spacing: Tok.Space.s3) {
                    Image(systemName: icon).font(t.icon(18)).foregroundStyle(t.p.accent)
                        .frame(width: t.s(40), height: t.s(40))
                        .background(t.p.soft, in: RoundedRectangle(cornerRadius: t.s(9), style: .continuous))
                    TextField("Name", text: $name)
                        .textFieldStyle(.plain).font(t.font(16)).foregroundStyle(t.p.text)
                        .focused($nameFocused)
                        .onSubmit { save() }
                        .padding(.horizontal, t.s(12)).frame(height: t.s(40))
                        .background(t.p.bg, in: RoundedRectangle(cornerRadius: t.s(9), style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: t.s(9), style: .continuous).strokeBorder(t.p.border))
                }

                VStack(alignment: .leading, spacing: Tok.Space.s2) {
                    SectionLabel("Icon")
                    IconBrowser(selected: icon, columns: 14, height: t.s(210)) { icon = $0 }
                }

                if !model.feeds.isEmpty {
                    VStack(alignment: .leading, spacing: Tok.Space.s2) {
                        SectionLabel(picked.isEmpty ? "Feeds" : "Feeds · \(picked.count) chosen")
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass").font(.system(size: t.s(11))).foregroundStyle(t.p.textFaint)
                            TextField("Filter your feeds", text: $filter).textFieldStyle(.plain).font(t.font(Tok.Typo.control))
                        }
                        .padding(.horizontal, t.s(9)).frame(height: t.s(28))
                        .background(t.p.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(feeds) { f in
                                    let on = picked.contains(f.id)
                                    Button { if on { picked.remove(f.id) } else { picked.insert(f.id) } } label: {
                                        HStack(spacing: t.s(10)) {
                                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                                .font(t.icon()).foregroundStyle(on ? t.p.accent : t.p.textFaint)
                                            FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 16)
                                            Text(f.displayTitle).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.text).lineLimit(1)
                                            Spacer()
                                            if let c = model.collections.first(where: { $0.id == f.collectionID }), !c.isSystem {
                                                Text(c.name).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
                                            }
                                        }
                                        .padding(.horizontal, t.s(8)).frame(height: t.s(32)).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(height: t.s(200))
                        .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                        Text("Chosen feeds move here from the collection they're in now.")
                            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                    }
                }
            }
            .padding(.horizontal, t.s(24)).padding(.bottom, t.s(20))

            HStack {
                Spacer()
                PillButton(title: "Cancel") { close() }
                PillButton(title: editing == nil ? "Create" : "Save", primary: true) { save() }
                    .disabled(trimmed.isEmpty).opacity(trimmed.isEmpty ? 0.45 : 1)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, t.s(24)).padding(.vertical, t.s(14))
            .background(t.p.soft.opacity(0.6))
            .overlay(alignment: .top) { Rectangle().fill(t.p.hairline).frame(height: 0.5) }
        }
        .frame(width: t.s(560))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous).strokeBorder(t.p.border.opacity(0.7)))
        .elevation(.pop, t)
    }

    func save() {
        guard !trimmed.isEmpty else { return }
        model.saveCollection(mode, name: trimmed, icon: icon, feeds: picked)
        close()
    }

    func close() { model.collectionSheet = nil }
}
