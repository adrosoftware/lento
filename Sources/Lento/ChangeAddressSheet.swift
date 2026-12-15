// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// Point a subscription at a new feed address. Lento checks the address is a feed (a site's home
/// page works too), shows what it found, and only then saves. Articles, read state, tags and the
/// collection stay as they are.
struct ChangeAddressSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let feedID: Int64

    enum Phase: Equatable { case idle, checking, found, failed(String) }
    @State var input = ""
    @State var phase: Phase = .idle
    @State var found: DiscoveredFeed?
    @FocusState var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea().onTapGesture { close() }
            card
        }
        .onAppear {
            input = model.changeAddressInput
            focused = true
            // Opened from a failing feed's notice: look straight away.
            if let f = model.feed(feedID), input != f.url { Task { await check() } }
        }
        .onExitCommand { close() }
    }

    var card: some View {
        let feed = model.feed(feedID)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Tok.Space.s4) {
                HStack(alignment: .center, spacing: Tok.Space.s3) {
                    if let f = feed {
                        FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 36)
                            .clipShape(RoundedRectangle(cornerRadius: t.s(9), style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Change Feed Address").font(t.font(18, .semibold)).foregroundStyle(t.p.text)
                        Text(feed?.displayTitle ?? "").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
                    }
                    Spacer()
                    PlainIconButton(symbol: "xmark", help: "Close (Esc)") { close() }
                }

                HStack(spacing: Tok.Space.s3) {
                    Image(systemName: "link").font(.system(size: t.s(14), weight: .medium)).foregroundStyle(t.p.textFaint)
                    TextField("Feed or site address", text: $input)
                        .textFieldStyle(.plain).font(t.font(Tok.Typo.body + 1)).foregroundStyle(t.p.text)
                        .focused($focused)
                        .onSubmit { if phase == .found { save() } else { Task { await check() } } }
                        .onChange(of: input) { _, _ in if phase != .checking { phase = .idle; found = nil } }
                    if phase == .checking { ProgressView().controlSize(.small) }
                }
                .padding(.horizontal, t.s(14)).frame(height: t.s(44))
                .background(t.p.soft, in: RoundedRectangle(cornerRadius: t.s(12), style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: t.s(12), style: .continuous)
                    .strokeBorder(focused ? t.p.accent.opacity(0.6) : .clear, lineWidth: 1.5))

                result
                    .frame(maxWidth: .infinity, minHeight: t.s(44), alignment: .topLeading)

                Text("Articles, read state, tags and collection stay as they are.")
                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
            .padding(t.s(24))

            HStack(spacing: Tok.Space.s2) {
                Spacer()
                PillButton(title: "Cancel") { close() }
                if phase == .found {
                    PillButton(title: "Save", primary: true) { save() }.keyboardShortcut(.defaultAction)
                } else {
                    PillButton(title: "Check", primary: true) { Task { await check() } }
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || phase == .checking)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, t.s(24)).padding(.vertical, t.s(14))
            .background(t.p.soft.opacity(0.6))
            .overlay(alignment: .top) { Rectangle().fill(t.p.hairline).frame(height: 0.5) }
        }
        .frame(width: t.s(520))
        .background(t.p.bgElev, in: RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.sheet, style: .continuous).strokeBorder(t.p.border.opacity(0.7)))
        .elevation(.pop, t)
    }

    @ViewBuilder var result: some View {
        switch phase {
        case .idle:
            Text("Paste the new feed address, or the site's home page and Lento will find its feed.")
                .font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
        case .checking:
            Text("Checking…").font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted)
        case .found:
            if let f = found {
                HStack(spacing: Tok.Space.s3) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(t.p.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.feed.title.isEmpty ? (f.url.host ?? "Feed") : f.feed.title)
                            .font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text).lineLimit(1)
                        Text("\(f.feed.items.count) recent posts · \(f.url.host ?? "")\(f.url.path)")
                            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
        case .failed(let why):
            HStack(alignment: .top, spacing: Tok.Space.s2) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(t.p.gold)
                Text(why).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func check() async {
        let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        phase = .checking
        do {
            let feeds = try await model.discoverAll(q)
            guard let first = feeds.first else { phase = .failed("No feed found there."); return }
            found = first; phase = .found
        } catch {
            phase = .failed(FetchProblem(raw: "\(error)").message)
        }
    }

    func save() {
        guard let f = found else { return }
        if let why = model.changeFeedAddress(feedID, to: f) { phase = .failed(why); return }
        close()
    }

    func close() { model.changingAddress = nil; model.changeAddressInput = "" }
}
