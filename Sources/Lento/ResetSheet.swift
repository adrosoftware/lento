// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// "Reset Lento…": says exactly what goes, offers an OPML export first, and only then erases.
struct ResetSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var removeKeys = false
    @State var working = false

    static let erased = [
        "All feeds, collections, tags and smart feeds",
        "All articles, notes, stars and read state",
        "Cached pages, favicons, website data and cookies",
        "Themes you imported and library backups",
        "Every preference, so the welcome screen shows again",
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea().onTapGesture { if !working { close() } }
            card
        }
        .onExitCommand { if !working { close() } }
    }

    var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Tok.Space.s4) {
                HStack(spacing: Tok.Space.s3) {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: t.s(18), weight: .semibold))
                        .foregroundStyle(t.p.danger)
                    Text("Reset \(AppPaths.appName)?").font(t.font(18, .semibold)).foregroundStyle(t.p.text)
                    Spacer()
                    PlainIconButton(symbol: "xmark", help: "Close (Esc)") { close() }.disabled(working)
                }
                Text("\(AppPaths.appName) starts over as if it were just installed. This erases:")
                    .font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textMuted)
                VStack(alignment: .leading, spacing: Tok.Space.s2) {
                    ForEach(Self.erased, id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: Tok.Space.s2) {
                            Circle().fill(t.p.textFaint).frame(width: 4, height: 4).offset(y: -2)
                            Text(line).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.text)
                        }
                    }
                }
                Toggle(isOn: $removeKeys) {
                    Text("Also remove AI provider keys from the Keychain").font(t.font(Tok.Typo.body)).foregroundStyle(t.p.text)
                }
                .toggleStyle(.checkbox)
                HStack(spacing: Tok.Space.s2) {
                    Text("It can't be undone. Keep your subscriptions with an OPML file first.")
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                    Spacer()
                    PillButton(title: "Export OPML…", icon: "square.and.arrow.up") { model.exportOPML() }
                }
            }
            .padding(t.s(24))
            HStack(spacing: Tok.Space.s2) {
                Spacer()
                PillButton(title: "Cancel") { close() }.disabled(working)
                PillButton(title: working ? "Resetting…" : "Erase and Restart", danger: true) {
                    working = true
                    Task { await model.resetEverything(removeAIKeys: removeKeys) }
                }
                .disabled(working)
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

    func close() { model.resetOpen = false }
}
