// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import AI

/// Above today's brief in the reader: when it was updated, what's waiting, and Update.
struct BriefBar: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        VStack(alignment: .leading, spacing: t.s(4)) {
            HStack(spacing: t.s(8)) {
                Image(systemName: "sparkle").font(.system(size: t.s(11), weight: .semibold)).foregroundStyle(t.p.accent)
                if model.briefWorking {
                    ProgressView().controlSize(.small)
                    Text(model.briefProgress ?? (model.prefs.aiConfig?.kind == .ollama ? "Updating… a local model can take a few minutes." : "Updating…"))
                } else if let b = model.brief, !b.isEmpty {
                    Text("Updated \(b.updatedAt.formatted(date: .omitted, time: .shortened))")
                    Text("·"); Text(b.seen.count == 1 ? "from 1 article published today" : "from \(b.seen.count) articles published today")
                    if model.briefPending > 0 {
                        Text("·"); Text(model.briefPending == 1 ? "1 new article since" : "\(model.briefPending) new articles since")
                    }
                    Text("·")
                    Text(model.prefs.aiBriefInterval == .manual ? "updates when you ask" : "updates \(model.prefs.aiBriefInterval.label.lowercased()) as articles arrive")
                }
                Spacer()
                if model.brief?.isEmpty == false {
                    PillButton(title: "Rewrite", quiet: true) { Task { await model.updateBrief(force: true, fresh: true) } }
                        .disabled(model.briefWorking)
                        .help("Write today's brief again from every article published today")
                    PillButton(title: "Update", quiet: true) { Task { await model.updateBrief(force: true) } }
                        .disabled(model.briefWorking || model.briefPending == 0)
                }
            }
            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).monospacedDigit()
            if let e = model.briefError {
                Text(e).font(t.font(Tok.Typo.small)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, t.s(20)).padding(.vertical, t.s(8))
        .background(t.p.accentSoft.opacity(0.35))
        .overlay(alignment: .bottom) { Rectangle().fill(t.p.hairline).frame(height: 0.5) }
        .task { model.loadBrief() }
    }
}

/// Today's brief before it's started: what it is, what it sends, and Start.
struct BriefStart: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        VStack(alignment: .leading, spacing: t.s(14)) {
            HStack(spacing: t.s(6)) {
                Image(systemName: "sparkle").font(.system(size: t.s(12), weight: .semibold)).foregroundStyle(t.p.accent)
                Text("Lento").font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textFaint)
            }
            Text("Today so far").font(t.serif(30, .semibold)).foregroundStyle(t.p.text)
            Text("A short brief of today's articles: the day's main stories in a few plain sentences, where each one comes from, and what's new since the last update. It keeps itself up to date as articles arrive.")
                .font(t.serif(17)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
            Text("It sends the titles, feed names and opening paragraphs of today's articles to \(model.prefs.aiConfig?.kind.label ?? "your AI"), never whole articles, each article once, and after the first time only the ones that are new. Change how often in Settings › AI.")
                .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: t.s(10)) {
                if model.briefWorking {
                    ProgressView().controlSize(.small)
                    Text(model.prefs.aiConfig?.kind == .ollama ? "Writing today's brief… a local model can take a few minutes." : "Writing today's brief…")
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                } else {
                    PillButton(title: "Start Today's Brief") { Task { await model.updateBrief(force: true) } }
                        .disabled(model.briefPending == 0)
                    Text(model.briefPending == 0 ? "Nothing has arrived today yet." : model.briefPending == 1 ? "1 article so far today." : "\(model.briefPending) articles so far today.")
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                }
            }
            if let e = model.briefError {
                Text(e).font(t.font(Tok.Typo.small)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .frame(maxWidth: t.s(620), alignment: .leading)
        .padding(.horizontal, t.s(40)).padding(.top, t.s(56))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(t.p.bg)
        .task { model.loadBrief() }
    }
}

/// Above every brief: the day before and the day after (⌥← / ⌥→).
struct BriefDayBar: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        let older = model.adjacentBrief(-1), newer = model.adjacentBrief(1)
        HStack(spacing: t.s(6)) {
            step(older, label: older?.title ?? "Previous day", symbol: "chevron.left", leading: true) { model.showAdjacentBrief(-1) }
                .help("The day before (⌥←)")
            Spacer()
            step(newer, label: newer?.title ?? "Next day", symbol: "chevron.right", leading: false) { model.showAdjacentBrief(1) }
                .help("The day after (⌥→)")
        }
        .font(t.font(Tok.Typo.small))
        .padding(.horizontal, t.s(20)).padding(.vertical, t.s(6))
    }

    func step(_ target: ArticleSummary?, label: String, symbol: String, leading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: t.s(4)) {
                if leading { Image(systemName: symbol).font(.system(size: t.s(10), weight: .semibold)) }
                Text(label).lineLimit(1)
                if !leading { Image(systemName: symbol).font(.system(size: t.s(10), weight: .semibold)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(target == nil ? t.p.textFaint.opacity(0.5) : t.p.textMuted)
        .disabled(target == nil)
        .linkCursor()
    }
}
