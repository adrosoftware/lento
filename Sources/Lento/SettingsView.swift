// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AVFoundation
import AI
import Storage
import ReaderCore

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, appearance, reading, ai
    var id: String { rawValue }
    var label: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .reading: "Reading"
        case .ai: "AI"
        }
    }
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .reading: "book"
        case .ai: "sparkle"
        }
    }
}

/// Settings as a modal over the main window, laid out like Poiesis's SettingsModal: a title with a
/// close button, a 188pt category list, and flat groups of rows on the page background.
struct SettingsModal: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        @Bindable var model = model
        ZStack {
            // `.ps-settings-page`: a scrim over the window; a click outside closes.
            Color.black.opacity(t.dark ? 0.5 : 0.32).ignoresSafeArea()
                .onTapGesture { model.settingsOpen = false }

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Settings").font(t.font(19, .semibold)).foregroundStyle(t.p.text)
                    Spacer()
                    PlainIconButton(symbol: "xmark", help: "Close (Esc)") { model.settingsOpen = false }
                }
                .padding(.bottom, t.s(14))

                HStack(alignment: .top, spacing: t.s(32)) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(SettingsCategory.allCases) { c in
                            SettingsNavItem(category: c, active: model.settingsCategory == c) { model.settingsCategory = c }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: t.s(188))

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            switch model.settingsCategory {
                            case .general: GeneralSettings()
                            case .appearance: AppearanceSettings()
                            case .reading: ReadingSettings()
                            case .ai: AISettings()
                            }
                        }
                        .padding(.trailing, Tok.Space.s2).padding(.bottom, Tok.Space.s6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.automatic)
                    .id(model.settingsCategory)
                }
            }
            .padding(.top, t.s(18)).padding(.horizontal, t.s(22))
            .frame(maxWidth: 920, maxHeight: 760)
            .background {
                // Shadow on the panel shape only, so text and controls don't cast one.
                RoundedRectangle(cornerRadius: Tok.Radius.surface).fill(t.p.bg)
                    .shadow(color: .black.opacity(t.dark ? 0.6 : 0.28), radius: 30, y: 24)
            }
            .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface).stroke(t.dark ? Color.white.opacity(0.08) : t.p.border, lineWidth: 1))
            .padding(Tok.Space.s7 - Tok.Space.s1) // 40pt from the window edges
            .environment(\.settingsFlat, true)
        }
    }
}

/// `.ps-settings-navitem`: 32pt rows, 7pt radius, muted until hovered; the active one sits on the sunken colour.
struct SettingsNavItem: View {
    @Environment(\.theme) var t
    let category: SettingsCategory
    let active: Bool
    let action: () -> Void
    @State var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: t.s(9)) {
                Image(systemName: category.icon).font(t.icon(Tok.Icon.side)).frame(width: t.s(Tok.Size.sideIcon))
                Text(category.label).font(t.font(14, active ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .foregroundStyle(active || hover ? t.p.text : t.p.textMuted)
            .padding(.horizontal, t.s(10)).frame(minHeight: t.s(32))
            .background(active ? t.p.sunken : hover ? t.p.soft : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct AppearanceSettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        @Bindable var model = model
        SettingsGroup(title: "Theme") {
            SettingsRow(label: "Appearance", hint: "Follow the system, or always light or dark.") {
                Segmented(options: Appearance.allCases.map { ($0, $0.label) }, value: $model.prefs.appearance)
            }
            SettingsRow(label: "Interface size", hint: "Scales text and controls.") {
                Segmented(options: [(1.0, "100%"), (1.15, "115%"), (1.3, "130%"), (1.5, "150%")], value: $model.prefs.uiScale)
            }
            SettingsRow(label: "Sidebar in light theme", hint: "Poiesis's dark sidebar, or a light one.") {
                Segmented(options: [(true, "Dark"), (false, "Light")], value: $model.prefs.sidebarDarkInLight)
            }
            SettingsRow(label: "Smart Feeds in the sidebar", hint: "Right under Today and the Calendar, or after your collections and tags.") {
                Segmented(options: [(true, "On top"), (false, "At the bottom")], value: $model.prefs.smartFeedsOnTop)
            }
        }
        SettingsGroup(title: "Color theme") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: t.s(150)), spacing: Tok.Space.s3)], spacing: Tok.Space.s3) {
                ForEach(model.themes) { th in themeCard(th) }
            }
            .padding(.bottom, Tok.Space.s3)
            SettingsRow(label: "Import a theme", hint: "Any Poiesis theme file (.json). Missing colors use Phi.") {
                PillButton(title: "Import…") { model.importTheme() }
            }
            SettingsRow(label: "Poiesis themes", hint: model.poiesisThemesLinked
                        ? "Themes you install in Poiesis show up here."
                        : "Let Lento read the themes you installed in Poiesis (read-only).") {
                if model.poiesisThemesLinked {
                    PillButton(title: "Unlink") { model.unlinkPoiesisThemes() }
                } else {
                    PillButton(title: "Use Poiesis Themes…") { model.linkPoiesisThemes() }
                }
            }
        }
    }

    /// A tiny window in the theme's colors: sidebar, a page with lines of text, and the accent.
    func themeCard(_ th: ThemeFile) -> some View {
        let dark = model.resolvedDark
        let tokens = (dark ? th.dark : th.light) ?? (dark ? Palette.phiDark : Palette.phiLight)
        let p = Palette(tokens, fallback: dark ? Palette.phiDark : Palette.phiLight)
        let on = model.prefs.colorTheme == th.id
        return Button { model.prefs.colorTheme = th.id } label: {
            VStack(alignment: .leading, spacing: Tok.Space.s2) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2).fill(i == 0 ? p.accent : p.textFaint.opacity(0.5))
                                .frame(width: i == 0 ? 22 : 18, height: 4)
                        }
                    }
                    .padding(8).frame(width: 40, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
                    .background(p.bgSidebar)
                    VStack(alignment: .leading, spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(p.text).frame(width: 46, height: 5)
                        ForEach([70, 62, 66], id: \.self) { w in
                            RoundedRectangle(cornerRadius: 2).fill(p.textMuted.opacity(0.55)).frame(width: CGFloat(w), height: 3)
                        }
                        Capsule().fill(p.accent).frame(width: 26, height: 8).padding(.top, 2)
                    }
                    .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(p.bg)
                }
                .frame(height: t.s(74))
                .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Tok.Radius.control)
                    .strokeBorder(on ? t.p.accent : t.p.border, lineWidth: on ? 2 : 1))
                HStack(spacing: 4) {
                    Text(th.label).font(t.font(Tok.Typo.small, on ? .semibold : .medium)).foregroundStyle(t.p.text)
                    if on { Image(systemName: "checkmark").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.accent) }
                }
                // A theme with one mode: Phi stands in for the other, and the card says so.
                if th.id != "phi", (th.light == nil) != (th.dark == nil) {
                    Text(th.light == nil ? "Dark only · Phi when light" : "Light only · Phi when dark")
                        .font(t.font(11)).foregroundStyle(t.p.textFaint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(th.description ?? th.label)
    }
}

struct ReadingSettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    var body: some View {
        @Bindable var model = model
        SettingsGroup(title: "Text") {
            SettingsRow(label: "Typeface") {
                Segmented(options: ReaderFont.allCases.map { ($0, $0.label) }, value: $model.prefs.readerFont)
            }
            SettingsRow(label: "Text size") {
                Stepper("\(Int(model.prefs.readerSize)) pt", value: $model.prefs.readerSize, in: 14...28, step: 1)
            }
            SettingsRow(label: "Line length", hint: "Characters per line; 65–75 reads best.") {
                Stepper("\(model.prefs.readerChars)", value: $model.prefs.readerChars, in: 50...100, step: 2)
            }
            SettingsRow(label: "Show images and embeds", hint: "Off keeps articles to just the text.") {
                Toggle("", isOn: $model.prefs.showImages).toggleStyle(.ps).labelsHidden()
            }
        }
        SettingsGroup(title: "Lists") {
            SettingsRow(label: "Same story once", hint: "When several feeds carry the same link or headline, show it once and list the others on the article.") {
                Toggle("", isOn: $model.prefs.sameStoryOnce).toggleStyle(.ps).labelsHidden()
            }
        }
        ListenSettings()
        SettingsGroup(title: "Muted") {
            VStack(alignment: .leading, spacing: Tok.Space.s2) {
                Text("Articles that match are hidden from every list, not deleted. Search still finds them. Mute words for one feed in its Feed Settings.")
                    .font(t.font(12)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
                MuteEditor()
            }
            .padding(.vertical, Tok.Space.s2)
            SettingsRow(label: "Show muted articles", hint: model.mutedCount == 0 ? "Nothing is hidden right now."
                        : model.mutedCount == 1 ? "1 article is hidden." : "\(model.mutedCount) articles are hidden.") {
                Toggle("", isOn: $model.prefs.showMuted).toggleStyle(.ps).labelsHidden()
            }
        }
        .onAppear { model.refreshMutedCount() }
        RecentlyDeletedSettings()
        Text("⌫ delete · j / k move · space next unread · s star · t tag · m read · o open · ⌘. reading mode · ⌘P everything")
            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) var model
    var body: some View {
        @Bindable var model = model
        SettingsGroup(title: "Refresh") {
            SettingsRow(label: "Check for new articles", hint: "While the app is running.") {
                Picker("", selection: $model.prefs.refreshMinutes) {
                    Text("Every 15 minutes").tag(15); Text("Every 30 minutes").tag(30)
                    Text("Every hour").tag(60); Text("Every 3 hours").tag(180); Text("Manually").tag(0)
                }.labelsHidden().frame(width: 180)
            }
            SettingsRow(label: "Feed timeout", hint: "How long a feed or article page may take before Lento gives up. Raise it for slow sites.") {
                Picker("", selection: $model.prefs.feedTimeout) {
                    ForEach([10, 20, 30, 60, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                }.labelsHidden().frame(width: 180)
            }
            SettingsRow(label: "Mark a feed broken after", hint: "Failed refreshes in a row, so one slow moment doesn't flag a feed.") {
                Picker("", selection: $model.prefs.brokenAfter) {
                    ForEach([1, 2, 3, 5, 10], id: \.self) { Text($0 == 1 ? "1 failure" : "\($0) failures").tag($0) }
                }.labelsHidden().frame(width: 180)
            }
            SettingsRow(label: "Launch at login") {
                Toggle("", isOn: $model.prefs.launchAtLogin).toggleStyle(.ps).labelsHidden()
            }
            SettingsRow(label: "Unread count on Dock icon", hint: "Off by default: the app uses dots, not counts.") {
                Toggle("", isOn: $model.prefs.dockBadge).toggleStyle(.ps).labelsHidden()
            }
            SettingsRow(label: "Show in menu bar", hint: "Opens Lento, shows what's unread and refreshes. Lento keeps running when you close its window.") {
                Toggle("", isOn: $model.prefs.menuBarIcon).toggleStyle(.ps).labelsHidden()
            }
            if model.prefs.menuBarIcon {
                SettingsRow(label: "Unread count in menu bar") {
                    Toggle("", isOn: $model.prefs.menuBarCount).toggleStyle(.ps).labelsHidden()
                }
            }
        }
        NotificationSettings()
        UpdateSettings()
        SettingsGroup(title: "Subscriptions") {
            SettingsRow(label: "OPML", hint: "You can also drop an .opml file onto the window.") {
                HStack {
                    PillButton(title: "Import…") { model.chooseOPMLToImport() }
                    PillButton(title: "Export…") { model.exportOPML() }
                }
            }
            SettingsRow(label: "Library folder", hint: AppPaths.support.path) {
                PillButton(title: "Show") { NSWorkspace.shared.open(AppPaths.support) }
            }
            SettingsRow(label: "Start over", hint: "Erase every feed, article and setting, then begin again from the welcome screen.") {
                PillButton(title: "Reset \(AppPaths.appName)…", danger: true) { model.resetOpen = true }
            }
            SettingsRow(label: "Welcome", hint: "The first-launch tour, with the starter feeds.") {
                PillButton(title: "Show") { model.onboardingOpen = true; NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true || $0.canBecomeMain }?.makeKeyAndOrderFront(nil) }
            }
        }
    }
}

struct AISettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var key = ""
    @State var testing = false
    @State var testResult: String?
    @State var testOK = false
    /// The local Ollama server, checked when the AI settings open.
    @State var ollama: Ollama.Status?
    /// A hosted provider waiting for the reader's consent before it's chosen.
    @State var consentFor: AIProviderKind?

    /// The provider menu: a hosted provider asks for consent first.
    var providerSelection: Binding<AIProviderKind?> {
        Binding(get: { model.prefs.aiConfig?.kind }, set: { (kind: AIProviderKind?) in
            if let kind, kind.hosted, !model.prefs.aiProviderConsent.contains(kind.rawValue) {
                consentFor = kind
            } else {
                choose(kind)
            }
        })
    }

    func choose(_ kind: AIProviderKind?) {
        model.prefs.aiConfig = kind.map { AIConfig(kind: $0) }
        key = kind.flatMap { AIKeychain.load($0) } ?? ""
        model.refreshAIReady()
        testResult = nil
        if kind == .ollama { Task { await detectOllama() } }
    }

    var body: some View {
        @Bindable var model = model
        let config = model.prefs.aiConfig
        VStack(alignment: .leading, spacing: 0) {
            Text("Optional. Bring your own AI provider. Without one, Lento shows no AI at all. Nothing is sent until you ask for key points or turn on Priority sort. Keys stay in your Mac's Keychain.")
                .font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textMuted).padding(.bottom, Tok.Space.s5)
                .fixedSize(horizontal: false, vertical: true)
            SettingsGroup(title: "Provider") {
                SettingsRow(label: "Provider", hint: config == nil && AppleAI.status == .ready
                            ? "Suggested: Apple Intelligence runs on this Mac. No key, no cost, nothing leaves your Mac." : nil) {
                    Picker("", selection: providerSelection) {
                        Text("None").tag(AIProviderKind?.none)
                        ForEach(AIProviderKind.offered) { Text($0.label).tag(AIProviderKind?.some($0)) }
                    }.labelsHidden().frame(width: 220)
                }
                if let c = config, c.kind == .apple {
                    let status = AppleAI.status
                    SettingsRow(label: "Status", hint: status == .ready
                                ? "A small model: Lento sends it less at a time (long articles in parts, fewer articles per brief update). Larger hosted models write better key points for long articles."
                                : nil) {
                        HStack(spacing: Tok.Space.s2) {
                            Text(status.plain).font(t.font(Tok.Typo.small)).foregroundStyle(status == .ready ? t.p.textMuted : .orange)
                                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 260, alignment: .trailing)
                            if status == .turnedOff {
                                PillButton(title: "Open Settings") { NSWorkspace.shared.open(AppleAI.settingsURL) }
                            }
                        }
                    }
                } else if let c = config, c.kind == .ollama {
                    ollamaModelRow(c)
                } else if let c = config {
                    SettingsRow(label: "Model", hint: "Any model id your provider accepts.") {
                        TextField(c.kind.suggestedModel, text: Binding(get: { c.model }, set: { model.prefs.aiConfig?.model = $0 }))
                            .textFieldStyle(.roundedBorder).frame(width: 240)
                    }
                }
                if let c = config {
                    if c.kind.editableBaseURL {
                        SettingsRow(label: "Base URL", hint: "OpenAI-compatible endpoint, e.g. http://localhost:11434/v1") {
                            TextField("https://…/v1", text: Binding(get: { c.baseURL }, set: { model.prefs.aiConfig?.baseURL = $0 }))
                                .textFieldStyle(.roundedBorder).frame(width: 240)
                        }
                    }
                    if c.kind.needsKey {
                        SettingsRow(label: "API key", hint: "Saved in the Keychain only.") {
                            SecureField("Paste key", text: $key)
                                .textFieldStyle(.roundedBorder).frame(width: 240)
                                .onSubmit { saveKey(c.kind) }
                                .onDisappear { saveKey(c.kind) }
                                .onChange(of: key) { _, _ in testResult = nil }
                        }
                    }
                    SettingsRow(label: "Connection", hint: testing ? (c.kind == .ollama ? "Working… a local model can take a minute the first time." : "Working…") : testResult) {
                        HStack {
                            if testing { ProgressView().controlSize(.small) }
                            PillButton(title: "Test connection") { Task { await test(c) } }
                        }
                    }
                }
            }
            if config != nil {
                SettingsGroup(title: "Features") {
                    SettingsRow(label: "Key points", hint: "3 to 5 points above the article, only when you press ✦ (⇧⌘K). Never replaces the article.") {
                        Toggle("", isOn: $model.prefs.aiSummaries).toggleStyle(.ps).labelsHidden()
                    }
                    SettingsRow(label: "Priority sort", hint: "Adds Priority to the sort menu. Sends titles, feed names and how often you open each feed, never article text. Newest first stays the default.") {
                        Toggle("", isOn: $model.prefs.aiPriority).toggleStyle(.ps).labelsHidden()
                    }
                    SettingsRow(label: "Today so far", hint: "A written summary of the day at the top of Today, updated as articles arrive. Each new article's opening paragraphs are sent once, to write a short digest kept on this Mac; each update then sends the new articles' titles and digests (up to \(DailyBrief.maxItems)) with the brief so far. Skipped in Low Power Mode unless you ask.") {
                        Toggle("", isOn: $model.prefs.aiBrief).toggleStyle(.ps).labelsHidden()
                    }
                    if model.prefs.aiBrief {
                        SettingsRow(label: "Update the brief", hint: "After a refresh brings new articles, at most this often.") {
                            Picker("", selection: $model.prefs.aiBriefInterval) {
                                ForEach(DailyBrief.Interval.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        SettingsRow(label: "Brief from", hint: "Which feeds the brief reads.") {
                            Picker("", selection: Binding(get: { model.prefs.aiBriefCollections.first ?? 0 },
                                                          set: { model.prefs.aiBriefCollections = $0 == 0 ? [] : [$0] })) {
                                Text("All feeds").tag(Int64(0))
                                ForEach(model.collections) { c in Text(c.name).tag(c.id) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        SettingsRow(label: "Leave out articles I've read", hint: "") {
                            Toggle("", isOn: $model.prefs.aiBriefSkipRead).toggleStyle(.ps).labelsHidden()
                        }
                    }
                    SettingsRow(label: "Ask before sending", hint: "Show again what is sent, the next time you use each feature.") {
                        Button("Ask Again") { model.prefs.aiSummaryConsent = false; model.prefs.aiPriorityConsent = false; model.prefs.sortPriority = false; model.prefs.aiBriefConsent = false }
                            .disabled(!model.prefs.aiSummaryConsent && !model.prefs.aiPriorityConsent && !model.prefs.aiBriefConsent)
                    }
                }
                SettingsGroup(title: "Usage") {
                    let u = model.store.aiUsage()
                    SettingsRow(label: "This month", hint: "\(u.requests) requests · \(u.inputTokens + u.outputTokens) tokens") { EmptyView() }
                    SettingsRow(label: "Monthly limit", hint: "Requests stop at this number until next month.") {
                        Picker("", selection: $model.prefs.aiLimit.monthlyRequests) {
                            ForEach([50, 100, 300, 1000, 0], id: \.self) { Text($0 == 0 ? "No limit" : "\($0) requests").tag($0) }
                        }.labelsHidden().frame(width: 160)
                    }
                    SettingsRow(label: "Cached results", hint: "Key points and priority scores are kept, so asking twice costs nothing.") {
                        PillButton(title: "Clear") { try? model.store.aiClearCache(); model.summary = [:]; model.priority = [:] }
                    }
                }
            }
        }
        .onAppear {
            if let k = config?.kind { key = AIKeychain.load(k) ?? "" }
            if config?.kind == .ollama { Task { await detectOllama() } }
        }
        .alert(consentFor.map { "Send articles to \($0.label)?" } ?? "",
               isPresented: Binding(get: { consentFor != nil }, set: { if !$0 { consentFor = nil } }),
               presenting: consentFor) { kind in
            Button("Agree and Use \(kind.label)") {
                model.prefs.aiProviderConsent.append(kind.rawValue)
                choose(kind)
                consentFor = nil
            }
            Button("Cancel", role: .cancel) { consentFor = nil }
        } message: { kind in
            Text(Self.consentText(kind))
        }
    }

    /// App Review 5.1.2(i): what is sent, to whom, before a hosted provider is chosen.
    static func consentText(_ kind: AIProviderKind) -> String {
        let who = kind.recipient
        return "When you use an AI feature, Lento sends parts of your articles straight from this Mac to \(who): the title and text of an article for key points; titles and feed names for Priority sort; titles and opening paragraphs for Today so far. Nothing is sent until you use a feature, and nothing goes to the developer of Lento. What the provider does with it is set by its own terms and privacy policy, under your account and key."
    }

    /// Ollama's installed models in a menu, or what to do when there are none.
    @ViewBuilder func ollamaModelRow(_ c: AIConfig) -> some View {
        switch ollama {
        case .models(let names):
            SettingsRow(label: "Model", hint: "Models installed in Ollama on this Mac.") {
                HStack {
                    Picker("", selection: Binding(get: { c.model }, set: { model.prefs.aiConfig?.model = $0; testResult = nil })) {
                        ForEach(names.contains(c.model) ? names : [c.model] + names, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(width: 200)
                    Button { Task { await detectOllama() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("Look again")
                }
            }
        case .noModels:
            SettingsRow(label: "Model", hint: "Ollama has no models yet. In Terminal, run: ollama pull llama3.2, then look again.") {
                PillButton(title: "Look Again") { Task { await detectOllama() } }
            }
        case .notRunning:
            SettingsRow(label: "Model", hint: "Ollama isn't running. Open the Ollama app, then look again. (Get it at ollama.com.)") {
                PillButton(title: "Look Again") { Task { await detectOllama() } }
            }
        case nil:
            SettingsRow(label: "Model", hint: "Looking for Ollama…") { ProgressView().controlSize(.small) }
        }
    }

    func detectOllama() async {
        let base = model.prefs.aiConfig?.baseURL ?? AIProviderKind.ollama.defaultBaseURL
        let s = await Ollama.status(baseURL: base)
        ollama = s
        // Use an installed model when the one set isn't there (the default may not be installed).
        if case .models(let names) = s, let cur = model.prefs.aiConfig?.model, !names.contains(cur), let first = names.first {
            model.prefs.aiConfig?.model = first
            model.refreshAIReady()
        }
    }

    func saveKey(_ kind: AIProviderKind) {
        try? AIKeychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: kind)
        model.refreshAIReady()
    }

    func test(_ c: AIConfig) async {
        if c.kind.needsKey { saveKey(c.kind) }
        testing = true; testResult = nil
        defer { testing = false }
        do {
            let p = try AIFactory.provider(c, key: AIKeychain.load(c.kind))
            let r = try await p.chat(system: "Reply with the single word: ok", messages: [AIMessage(.user, "ping")], maxTokens: 16)
            testOK = true
            testResult = c.kind == .ollama ? "Connected: \(r.model) answered." : "Connected to \(r.model)."
        } catch let e as AIError {
            testOK = false; testResult = e.description
        } catch {
            testOK = false; testResult = error.localizedDescription
        }
    }
}


/// The main switch, what macOS currently allows, and who is set to notify.
struct NotificationSettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    var body: some View {
        let denied = model.notificationStatus == .denied
        let feedsOn = model.feeds.filter(\.notify).count
        let smartOn = model.smartFeeds.filter(\.notify).count
        SettingsGroup(title: "Notifications") {
            SettingsRow(label: "Notifications", hint: hint(feeds: feedsOn, smart: smartOn)) {
                Toggle("", isOn: Binding(get: { model.prefs.notifications && !denied }, set: { on in
                    if on { model.enableNotifications() } else { model.prefs.notifications = false }
                })).toggleStyle(.ps).labelsHidden().disabled(denied)
            }
            if denied {
                HStack(alignment: .firstTextBaseline, spacing: Tok.Space.s2) {
                    Image(systemName: "bell.slash").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.textFaint)
                    Text("macOS has notifications for Lento turned off.")
                        .font(t.font(12)).foregroundStyle(t.p.textMuted)
                    Spacer(minLength: 0)
                    PillButton(title: "Open System Settings", quiet: true) { model.openNotificationSettings() }
                }
                .padding(.vertical, Tok.Space.s2)
            }
        }
        .onAppear { model.checkNotificationStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.checkNotificationStatus() }
    }

    func hint(feeds: Int, smart: Int) -> String {
        var parts: [String] = []
        if feeds > 0 { parts.append(feeds == 1 ? "1 feed" : "\(feeds) feeds") }
        if smart > 0 { parts.append(smart == 1 ? "1 Smart Feed" : "\(smart) Smart Feeds") }
        let who = parts.isEmpty ? "Choose feeds in Feed Settings, or Smart Feeds in their editor."
                                : "On for " + parts.joined(separator: " and ") + "."
        return "One notification per feed after a refresh, never one per article. Muted articles and repeated stories stay quiet. " + who
    }
}

/// Settings › Reading › Listen: a voice per language, the pace, and where to get better voices.
struct ListenSettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State private var languages = Voices.settingsLanguages()
    @State private var refresh = 0

    var body: some View {
        @Bindable var model = model
        SettingsGroup(title: "Listen") {
            ForEach(languages, id: \.self) { lang in
                let groups = Voices.grouped(lang)
                let best = Voices.best(for: lang)
                let system = Voices.usesSystem(lang, chosen: model.prefs.listenVoices)
                let bestName = Voices.usesSystem(lang, chosen: [:]) ? "System voice" : best?.name
                SettingsRow(label: languages.count > 1 ? "\(Voices.languageName(lang)) voice" : "Voice",
                            hint: system ? "Reads with your Mac's system voice, set in System Settings › Accessibility › Read & Speak. It can be a Siri voice."
                                : Voices.voice(for: lang, chosen: model.prefs.listenVoices).map { "Reads with \($0.name)" + (Voices.qualityLabel($0).map { " (\($0))." } ?? ", a basic voice.") }) {
                    HStack(spacing: Tok.Space.s2) {
                        Picker("", selection: Binding(get: { model.prefs.listenVoices[lang] ?? "" },
                                                      set: { model.prefs.listenVoices[lang] = $0.isEmpty ? nil : $0 })) {
                            Text("Best available" + (bestName.map { " (\($0))" } ?? "")).tag("")
                            if lang == Voices.systemLanguage {
                                Text("System voice (Siri or your Mac's choice)").tag(Voices.systemID)
                            }
                            ForEach(groups, id: \.title) { g in
                                Section(g.title) {
                                    ForEach(g.voices, id: \.identifier) { v in
                                        Text([v.name, Voices.regionName(v)].compactMap { $0 }.joined(separator: " · ")).tag(v.identifier)
                                    }
                                }
                            }
                        }
                        .labelsHidden()
                        PlainIconButton(symbol: "play.circle", help: "Preview") {
                            let chosen = model.prefs.listenVoices
                            Listener.shared.preview(Voices.usesSystem(lang, chosen: chosen) ? nil : Voices.voice(for: lang, chosen: chosen),
                                                    rate: model.prefs.listenRate, language: lang)
                        }
                    }
                }
                if !Voices.hasPremium(lang) {
                    SettingsRow(label: "Premium voices: none installed",
                                hint: "Lento can only list voices already on this Mac. " + Voices.downloadSteps) {
                        PillButton(title: "Get Voices", quiet: true) { Voices.openVoiceSettings() }
                    }
                }
            }
            SettingsRow(label: "Speed", hint: "Changes take effect right away, also while Lento is reading.") {
                HStack(spacing: Tok.Space.s2) {
                    Image(systemName: "tortoise").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.textFaint)
                    Slider(value: $model.prefs.listenRate, in: 0.38...0.62).tint(t.p.accent)
                    Image(systemName: "hare").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.textFaint)
                }
            }
            Text("To read with a Siri voice, pick it as the System voice in Read & Speak. Premium voices are the next most natural.")
                .font(t.font(12)).foregroundStyle(t.p.textFaint).padding(.vertical, Tok.Space.s2)
        }
        .id(refresh)
        // Voices downloaded in System Settings show up as soon as Lento is back in front.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            languages = Voices.settingsLanguages(); refresh += 1
        }
    }
}


/// Articles deleted in the last 30 days, to put back. Deleted articles never return on refresh.
struct RecentlyDeletedSettings: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    @State var items: [FeedStore.DeletedArticle] = []

    var body: some View {
        SettingsGroup(title: "Recently Deleted") {
            VStack(alignment: .leading, spacing: Tok.Space.s2) {
                Text("Deleted articles (⌫ in the list) leave every list and don't come back when their feed refreshes, even if the feed changes their address. They can be restored for 30 days. To hide articles by word instead, use Muted; to keep them but move on, mark them read.")
                    .font(t.font(12)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
                if items.isEmpty {
                    Text("Nothing deleted in the last 30 days.").font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted)
                } else {
                    ForEach(items.prefix(50)) { d in
                        HStack(spacing: Tok.Space.s3) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.title.isEmpty ? "Untitled" : d.title).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text).lineLimit(1)
                                Text("\(d.feedTitle) · deleted \(d.deletedAt.formatted(.relative(presentation: .named)))")
                                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1)
                            }
                            Spacer()
                            Button("Restore") {
                                try? model.store.restoreDeleted([(d.feedID, d.guid)])
                                model.reloadArticles(); model.reloadSidebar(); model.updateBadge()
                                reload()
                            }
                        }
                    }
                    if items.count > 1 {
                        Button("Restore All") {
                            try? model.store.restoreDeleted(items.map { ($0.feedID, $0.guid) })
                            model.reloadArticles(); model.reloadSidebar(); model.updateBadge()
                            reload()
                        }
                    }
                }
            }
            .padding(.vertical, Tok.Space.s2)
        }
        .onAppear { reload() }
    }

    func reload() { items = model.store.recentlyDeleted() }
}
