// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore
import Storage
import AI

/// First launch: four calm, skippable screens. Re-open from Help › Welcome or the palette.
/// Nothing AI is ever preselected; there is no telemetry to opt into.
struct OnboardingView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    /// Set by the screenshot hooks to open on a given step.
    @MainActor static var startStep: Int = {
        // -LentoScreen onboarding-N opens on step N (screenshots).
        guard let s = Launch.screen, s.hasPrefix("onboarding-") else { return 0 }
        return Int(s.dropFirst("onboarding-".count)) ?? 0
    }()

    @State var step = OnboardingView.startStep
    @State var picked: Set<String> = StarterFeeds.preselected
    @State var working = false
    static let steps = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if step < Self.steps - 1 {
                    Button("Skip") { Task { await finish() } }
                        .buttonStyle(.plain).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textFaint)
                }
            }
            .padding(.horizontal, Tok.Space.s5).frame(height: t.s(Tok.Size.titlebar))

            Group {
                switch step {
                case 0: WelcomeStep()
                case 1: FeedsStep(picked: $picked)
                case 2: AppearanceStep()
                default: ExtrasStep()
                }
            }
            // The feed picker is tall and reads from the top; the short steps sit a little above centre.
            .frame(maxWidth: t.s(680), maxHeight: .infinity, alignment: step == 1 ? .top : .center)
            .padding(.bottom, step == 1 ? 0 : t.s(Tok.Size.titlebar))
            .padding(.horizontal, Tok.Space.s6)
            .id(step)
            .transition(.opacity)

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(t.p.bg)
        .animation(Tok.Motion.out(Tok.Motion.base), value: step)
    }

    var footer: some View {
        HStack(spacing: Tok.Space.s3) {
            if step > 0 { PillButton(title: "Back", quiet: true) { step -= 1 } }
            Spacer()
            if working { ProgressView().controlSize(.small) }
            PillButton(title: primaryTitle, primary: true) {
                if step < Self.steps - 1 { step += 1 } else { Task { await finish() } }
            }
            .disabled(working)
        }
        // Step dots stay in the middle whether or not Back is showing.
        .overlay {
            HStack(spacing: Tok.Space.s2) {
                ForEach(0..<Self.steps, id: \.self) { i in
                    Capsule().fill(i == step ? t.p.text : t.p.borderStrong)
                        .frame(width: t.s(i == step ? 18 : 6), height: t.s(6))
                }
            }
        }
        .padding(.horizontal, Tok.Space.s6).padding(.vertical, Tok.Space.s5)
    }

    var primaryTitle: String {
        switch step {
        case 0: "Get Started"
        case 1: picked.isEmpty ? "Continue" : "Continue with \(picked.count) feed\(picked.count == 1 ? "" : "s")"
        case Self.steps - 1: "Start Reading"
        default: "Continue"
        }
    }

    func finish() async {
        working = true
        if !picked.isEmpty { await model.subscribeStarter(picked) }
        working = false
        model.finishOnboarding()
    }
}

/// Shared step heading: big serif title and one muted line.
struct StepHeading: View {
    @Environment(\.theme) var t
    let title: String
    let line: String
    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            Text(title).font(t.serif(Tok.Typo.pageTitle, .bold)).foregroundStyle(t.p.text)
            Text(line).font(t.font(Tok.Typo.pageSubtitle)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, Tok.Space.s5)
    }
}

// MARK: 1 · Welcome

struct WelcomeStep: View {
    @Environment(\.theme) var t
    var body: some View {
        VStack(spacing: Tok.Space.s4) {
            Spacer(minLength: Tok.Space.s5)
            AppIconImage(size: t.s(112))
            Text("Welcome to \(AppPaths.appName)").font(t.serif(Tok.Typo.pageTitle + 4, .bold)).foregroundStyle(t.p.text)
                .padding(.top, Tok.Space.s2)
            Text("A calm place to read the web. Follow sites you like, read them without the noise, and keep your library small and fast.")
                .font(t.font(Tok.Typo.pageSubtitle + 1)).foregroundStyle(t.p.textMuted)
                .multilineTextAlignment(.center).frame(maxWidth: t.s(460))
            VStack(alignment: .leading, spacing: Tok.Space.s3) {
                point("sun.max", "Today, this week, this month", "Your reading, by when it arrived.")
                point("book", "Reading mode", "Just the words, in one quiet column.")
                point("sparkles", "Tidy Up", "See which feeds you never read, and let them go.")
                point("lock", "Yours", "No account, no tracking. Everything stays on this Mac.")
            }
            .padding(.top, Tok.Space.s5)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    func point(_ icon: String, _ title: String, _ line: String) -> some View {
        HStack(alignment: .top, spacing: Tok.Space.s3) {
            Image(systemName: icon).font(t.icon(15)).foregroundStyle(t.p.textFaint).frame(width: t.s(22))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
                Text(line).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textMuted)
            }
        }
    }
}

// MARK: 2 · Bring your feeds

struct FeedsStep: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @Binding var picked: Set<String>
    @State var url = ""
    @State var looking = false
    @State var lookError: String?
    @State var previewFor: StarterFeed?
    @State var preview: DiscoveredFeed?
    @State var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepHeading(title: "Bring your feeds", line: "Import the subscriptions you already have, paste a site, or start with a few good ones.")
            HStack(spacing: Tok.Space.s3) {
                importCard
                urlCard
            }
            .fixedSize(horizontal: false, vertical: true)
            SectionLabel("Starter feeds") {
                if !picked.isEmpty {
                    Button("Clear") { picked = [] }.buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
                }
            }
            .padding(.top, Tok.Space.s5).padding(.bottom, Tok.Space.s2).padding(.horizontal, Tok.Space.s1)
            HStack(alignment: .top, spacing: Tok.Space.s3) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Tok.Space.s4) {
                        ForEach(StarterFeeds.topics) { topic in topicBlock(topic) }
                    }
                    .padding(Tok.Space.s3)
                }
                .scrollIndicators(.never)
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                previewPane.frame(width: t.s(230))
            }
        }
    }

    var importCard: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            Label("Import OPML", systemImage: "square.and.arrow.down").font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
            Text("Drop an .opml file here, or choose one.").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
            Spacer(minLength: 0)
            PillButton(title: "Choose File…", quiet: true) { model.chooseOPMLToImport() }
        }
        .padding(Tok.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(dropTargeted ? t.p.selRow : t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface)
            .strokeBorder(dropTargeted ? t.p.accent : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.isFileURL }
            files.forEach { model.importOPML(from: $0) }
            return !files.isEmpty
        } isTargeted: { dropTargeted = $0 }
    }

    var urlCard: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            Label("Paste a site", systemImage: "link").font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
            Text("Any website or feed address. \(AppPaths.appName) finds the feed.").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
            Spacer(minLength: 0)
            HStack(spacing: Tok.Space.s2) {
                SearchField(placeholder: "example.com", text: $url)
                    .onSubmit { Task { await addURL() } }
                if looking { ProgressView().controlSize(.small) }
                PillButton(title: "Add", quiet: true) { Task { await addURL() } }.disabled(url.isEmpty || looking)
            }
            if let lookError { Text(lookError).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.danger).lineLimit(2) }
        }
        .padding(Tok.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
    }

    func topicBlock(_ topic: StarterTopic) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Tok.Space.s2) {
                Image(systemName: topic.icon).font(t.icon(Tok.Icon.inline)).foregroundStyle(t.p.textFaint)
                Text(topic.name).font(t.font(Tok.Typo.small, .semibold)).foregroundStyle(t.p.textMuted)
                Spacer()
                let all = Set(topic.feeds.map(\.url))
                Button(all.isSubset(of: picked) ? "None" : "All") {
                    if all.isSubset(of: picked) { picked.subtract(all) } else { picked.formUnion(all) }
                }
                .buttonStyle(.plain).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.accent).linkCursor()
            }
            .padding(.horizontal, Tok.Space.s2).padding(.bottom, Tok.Space.s1)
            ForEach(topic.feeds) { f in starterRow(f) }
        }
    }

    func starterRow(_ f: StarterFeed) -> some View {
        let on = picked.contains(f.url)
        let showing = previewFor == f
        return HStack(spacing: t.s(10)) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(t.icon(15))
                .foregroundStyle(on ? t.p.accent : t.p.borderStrong)
            FeedIcon(iconURL: nil, siteURL: "https://\(f.site)", feedURL: f.url, title: f.title, size: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: Tok.Space.s2) {
                    Text(f.title).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                    if f.isLinks {
                        // Roundups: each item points to another site.
                        Text("Links").font(t.font(Tok.Typo.tiny, .medium)).foregroundStyle(t.p.textMuted)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(t.p.soft, in: Capsule())
                            .help("A roundup of links to other sites")
                    }
                    if f.isBusy, let n = f.postsPerWeek {
                        // Lento is for calm reading: say up front which feeds post a lot.
                        Text("Busy · ~\(Int(n.rounded())) a week")
                            .font(t.font(Tok.Typo.tiny, .medium)).foregroundStyle(t.p.textMuted)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(t.p.soft, in: Capsule())
                    }
                }
                Text(f.blurb).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { Task { await showPreview(f) } } label: {
                Image(systemName: "info.circle").font(t.icon(Tok.Icon.inline))
                    .foregroundStyle(showing ? t.p.text : t.p.textFaint).frame(width: t.s(22), height: t.s(22))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Preview this feed")
        }
        .padding(.horizontal, Tok.Space.s2).padding(.vertical, t.s(7))
        .background(showing ? t.p.bgHover : .clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
        .contentShape(Rectangle())
        .onTapGesture { if on { picked.remove(f.url) } else { picked.insert(f.url) } }
    }

    @ViewBuilder var previewPane: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s3) {
            if let f = previewFor {
                if let p = preview {
                    FeedIcon(iconURL: p.feed.iconURL, siteURL: p.feed.siteURL ?? "https://\(f.site)", feedURL: f.url, title: f.title, size: 32)
                    Text(p.feed.title.isEmpty ? f.title : p.feed.title).font(t.serif(20, .bold)).foregroundStyle(t.p.text)
                    if let d = p.feed.description, !d.isEmpty {
                        Text(d).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).lineLimit(4)
                    }
                    Text(f.site).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent)
                    SectionLabel("Latest").padding(.top, Tok.Space.s1)
                    ForEach(Array(p.feed.items.prefix(4).enumerated()), id: \.offset) { _, it in
                        Text(it.title).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.text).lineLimit(2)
                    }
                } else {
                    HStack(spacing: Tok.Space.s2) {
                        ProgressView().controlSize(.small)
                        Text("Loading \(f.title)…").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                    }
                }
            } else {
                Image(systemName: "info.circle").font(t.icon(18)).foregroundStyle(t.p.textFaint)
                Text("Pick ⓘ beside a feed to see what it's about before you add it.")
                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(Tok.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface).strokeBorder(t.p.border))
    }

    func showPreview(_ f: StarterFeed) async {
        previewFor = f; preview = nil
        let d = try? await model.discover(f.url)
        if previewFor == f { preview = d }
    }

    func addURL() async {
        looking = true; lookError = nil
        defer { looking = false }
        do {
            let d = try await model.discover(url)
            if model.subscribe(d) != nil { model.show("Added \(d.feed.title.isEmpty ? (d.url.host ?? "feed") : d.feed.title)."); url = "" }
        } catch { lookError = "\(error)" }
    }
}

// MARK: 3 · Appearance and reading

struct AppearanceStep: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            StepHeading(title: "Make it yours", line: "Pick how it looks and how articles read. You can change all of this later in Settings.")
            HStack(alignment: .top, spacing: Tok.Space.s5) {
                VStack(spacing: 0) {
                    SettingsRow(label: "Appearance") {
                        Segmented(options: Appearance.allCases.map { ($0, $0.label) }, value: $model.prefs.appearance)
                    }
                    SettingsRow(label: "Interface size") {
                        Segmented(options: [(1.0, "100%"), (1.15, "115%"), (1.3, "130%"), (1.5, "150%")], value: $model.prefs.uiScale)
                    }
                    SettingsRow(label: "Typeface") {
                        Segmented(options: ReaderFont.allCases.map { ($0, $0.label) }, value: $model.prefs.readerFont)
                    }
                    SettingsRow(label: "Text size") {
                        Stepper("\(Int(model.prefs.readerSize)) pt", value: $model.prefs.readerSize, in: 14...28, step: 1)
                    }
                    SettingsRow(label: "Show images", hint: "Off keeps articles to just the text.") {
                        Toggle("", isOn: $model.prefs.showImages).toggleStyle(.ps).labelsHidden()
                    }
                }
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
                .frame(width: t.s(400))

                sample
            }
        }
    }

    /// A live sample of the reading column.
    var sample: some View {
        let size = model.prefs.readerSize
        let body: Font = model.prefs.readerFont == .serif ? t.serif(size) : t.font(size - 1)
        return VStack(alignment: .leading, spacing: Tok.Space.s3) {
            Text("Quanta Magazine").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.pageFaint)
            Text("The slow art of paying attention").font(t.serif(24, .bold)).foregroundStyle(t.p.text)
            Text("Reading well is mostly a matter of leaving room: for the sentence in front of you, and for the thought it starts.")
                .font(body).foregroundStyle(t.p.text).lineSpacing(t.s(size * 0.45))
            if model.prefs.showImages {
                RoundedRectangle(cornerRadius: Tok.Radius.control).fill(t.p.sunken).frame(height: t.s(70))
                    .overlay(Image(systemName: "photo").font(t.icon(18)).foregroundStyle(t.p.textFaint))
            }
        }
        .padding(Tok.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.p.bg, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface).strokeBorder(t.p.border))
    }
}

// MARK: 4 · Extras

struct ExtrasStep: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var aiHint: String {
        if let c = model.prefs.aiConfig {
            return c.kind == .apple ? "Apple Intelligence runs on this Mac: no key, no cost, nothing leaves your Mac. Change it any time in Settings › AI."
                                    : "Set up in Settings › AI. Nothing is sent until you ask."
        }
        let base = "Optional: key points, Priority sort and Today so far, from a provider you choose: Anthropic, OpenAI, Google, OpenRouter, or a local model. \(AppPaths.appName) ships no AI and no keys; nothing is sent until you ask."
        return AppleAI.status == .ready ? base + " Apple Intelligence runs on this Mac, free and private." : base
    }

    /// Settings opens over onboarding, at AI; closing it comes back here.
    func openAISettings() { model.settingsCategory = .ai; model.settingsOpen = true }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            StepHeading(title: "Two optional extras", line: "Both are off unless you turn them on.")
            VStack(spacing: 0) {
                SettingsRow(label: "Open at login", hint: "Start \(AppPaths.appName) when you log in, so feeds are fresh when you look.") {
                    Toggle("", isOn: $model.prefs.launchAtLogin).toggleStyle(.ps).labelsHidden()
                }
                SettingsRow(label: "Connect your own AI", hint: aiHint) {
                    HStack(spacing: Tok.Space.s2) {
                        if let c = model.prefs.aiConfig {
                            Text(c.kind.label).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                            PillButton(title: "Change…", quiet: true) { openAISettings() }
                        } else {
                            // Apple Intelligence on this Mac: one click, no key.
                            if AppleAI.status == .ready {
                                PillButton(title: "Use Apple Intelligence") {
                                    model.prefs.aiConfig = AIConfig(kind: .apple)
                                    model.refreshAIReady()
                                }
                            }
                            PillButton(title: AppleAI.status == .ready ? "Other…" : "Set Up…", quiet: true) { openAISettings() }
                        }
                    }
                }
            }
            .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
            HStack(spacing: Tok.Space.s3) {
                LogoMark().frame(width: t.s(20), height: t.s(17)).foregroundStyle(t.p.textFaint)
                Text("That's it. Today opens next, and your feeds start refreshing right away.")
                    .font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textMuted)
            }
            .padding(.top, Tok.Space.s6)
        }
    }
}
