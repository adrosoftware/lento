// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// Feeds that failed several refreshes in a row, grouped by what went wrong, each with its plain
/// reason and the one or two things worth doing. Shown in the sidebar only while there are some.
struct BrokenFeedsView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var selected: Set<Int64> = []
    @State var retrying = false

    var body: some View {
        let broken = model.brokenFeeds
        let groups = Dictionary(grouping: broken) { FetchProblem(raw: $0.lastError ?? "").cause }
        VStack(spacing: 0) {
            Color.clear.frame(height: Tok.Size.titlebar)
            ScrollView {
                VStack(alignment: .leading, spacing: Tok.Space.s6) {
                    VStack(alignment: .leading, spacing: Tok.Space.s2) {
                        Text("Broken Feeds").font(t.serif(Tok.Typo.pageTitle, .bold)).foregroundStyle(t.p.text)
                        Text(broken.isEmpty
                             ? "Every feed refreshed fine."
                             : "\(broken.count) feed\(broken.count == 1 ? "" : "s") failed \(model.prefs.brokenAfter) refreshes in a row. Lento keeps trying; nothing is removed unless you choose to.")
                            .font(t.font(Tok.Typo.pageSubtitle)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Tok.Space.s2) {
                            PillButton(title: retrying ? "Trying…" : "Try All Again") {
                                retrying = true
                                Task { await model.retryBroken(); retrying = false }
                            }
                            .disabled(retrying || broken.isEmpty)
                            if !selected.isEmpty {
                                PillButton(title: "Clear") { selected = [] }
                                PillButton(title: "Unsubscribe \(selected.count)", danger: true) {
                                    model.unsubscribe(Array(selected)); selected = []
                                }
                            }
                        }
                        .padding(.top, Tok.Space.s2)
                    }
                    .padding(.top, Tok.Space.s2)

                    ForEach(FetchProblem.Cause.allCases, id: \.self) { cause in
                        if let list = groups[cause], !list.isEmpty { group(cause, list) }
                    }
                }
                .frame(maxWidth: t.s(Tok.Size.pageColumn + 60), alignment: .leading)
                .padding(.horizontal, Tok.Space.s6).padding(.bottom, Tok.Space.s7 * 2)
                .frame(maxWidth: .infinity)
            }
        }
        .background(t.p.bg)
    }

    func group(_ cause: FetchProblem.Cause, _ list: [Feed]) -> some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            HStack(spacing: Tok.Space.s2) {
                Text(cause.label).font(t.font(Tok.Typo.rowTitle, .semibold)).foregroundStyle(t.p.text)
                Text("\(list.count)").font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textFaint).monospacedDigit()
                Spacer()
                Button("Select All") { selected.formUnion(list.map(\.id)) }
                    .buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
            }
            VStack(spacing: 0) { ForEach(list.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }) { row($0) } }
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        }
    }

    func row(_ f: Feed) -> some View {
        let on = selected.contains(f.id)
        let p = FetchProblem(raw: f.lastError ?? "")
        return HStack(alignment: .top, spacing: Tok.Space.s3) {
            Button { if on { selected.remove(f.id) } else { selected.insert(f.id) } } label: {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(t.icon(15))
                    .foregroundStyle(on ? t.p.accent : t.p.borderStrong)
            }
            .buttonStyle(.plain).padding(.top, 1)
            FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 18)
            VStack(alignment: .leading, spacing: 3) {
                Button { model.openFeed(f.id) } label: {
                    Text(f.displayTitle).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text).lineLimit(1)
                }
                .buttonStyle(.plain).linkCursor()
                Text(p.message).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
                Text(since(f)).font(t.font(Tok.Typo.tiny + 0.5)).foregroundStyle(t.p.textFaint).lineLimit(1)
                HStack(spacing: Tok.Space.s3) {
                    if model.activity(f.id).loading {
                        ProgressView().controlSize(.mini)
                    } else {
                        link("Try Again") { Task { await model.refresh(feedID: f.id) } }
                    }
                    if p.action == .findFeed {
                        link("Find the Feed Again") {
                            model.changeAddressInput = f.siteURL ?? URL(string: f.url)?.host ?? f.url
                            model.changingAddress = f.id
                        }
                    }
                    if f.readAsBrowser {
                        link("Stop Reading as a Browser") { model.setReadAsBrowser(f.id, false) }
                    } else if [.botCheck, .blocked, .slow].contains(p.cause) {
                        link("Read as a Browser") { model.setReadAsBrowser(f.id, true) }
                            .help("Some sites block feed readers but let browsers in. Lento then asks for this feed with Safari's user agent, still adding its own name.")
                    }
                    link("Change Address…") { model.changeAddressInput = f.url; model.changingAddress = f.id }
                    link("Unsubscribe") { model.unsubscribe([f.id]) }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tok.Space.s4).padding(.vertical, t.s(12))
        .overlay(alignment: .bottom) { Rectangle().fill(t.p.hairline).frame(height: 1).padding(.horizontal, Tok.Space.s4) }
    }

    func since(_ f: Feed) -> String {
        var parts = ["\(f.failCount) failed refresh\(f.failCount == 1 ? "" : "es") in a row"]
        if let d = f.failingSince { parts.append("since " + d.formatted(.relative(presentation: .named))) }
        parts.append(URL(string: f.url)?.host ?? f.url)
        return parts.joined(separator: " · ")
    }

    func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
    }
}
