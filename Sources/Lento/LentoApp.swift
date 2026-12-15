// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

@main
struct LentoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var model = AppModel()
    @State private var menuBar = MenuBarState.shared

    var body: some Scene {
        Window(AppPaths.appName, id: "main") {
            RootView()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { LentoCommands(model: model) }

        MenuBarExtra(isInserted: Binding(get: { menuBar.shown }, set: { on in guard menuBar.shown != on else { return }; menuBar.shown = on; menuBar.onToggle?(on) })) {
            MenuBarMenu(state: menuBar).environment(model)
        } label: {
            MenuBarLabel(count: menuBar.count)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// A voice may have been downloaded while Lento was in the background.
    func applicationDidBecomeActive(_ notification: Notification) { Voices.refresh() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Voices.refresh()
        Task { @MainActor in try? await Task.sleep(for: .seconds(3)); Listener.shared.prepare() }
    }

    /// With the menu bar icon, closing the window keeps Lento running (refreshing and notifying).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !Prefs.load().menuBarIcon
    }
}

struct LentoCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(AppPaths.appName)") { model.aboutOpen = true }
            if Updates.shared.available {
                Button("Check for Updates…") { Updates.shared.checkNow() }
                    .disabled(!Updates.shared.canCheck)
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { model.settingsOpen = true }.keyboardShortcut(",")
            Divider()
            Button("Reset \(AppPaths.appName)…") { model.resetOpen = true }
        }
        CommandGroup(replacing: .help) {
            Button("Welcome to \(AppPaths.appName)") { model.onboardingOpen = true }
        }
        CommandGroup(replacing: .newItem) {
            Button("Add Feed…") { model.addFeedOpen = true }.keyboardShortcut("n")
            Button("New Smart Feed…") {
                model.smartEditor = SmartFeed.blank
            }.keyboardShortcut("n", modifiers: [.command, .option])
            Button("New Collection…") { model.newCollection() }.keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Import OPML…") { model.chooseOPMLToImport() }
            Button("Export OPML…") { model.exportOPML() }
        }
        // Edit › Find: in the open article; with no article open, ⌘F searches all articles.
        CommandGroup(replacing: .textEditing) {
            Menu("Find") {
                Button("Find…") { model.findInArticle() }.keyboardShortcut("f")
                Button("Find Next") { ArticleFind.shared.next() }.keyboardShortcut("g")
                    .disabled(!ArticleFind.shared.isOpen)
                Button("Find Previous") { ArticleFind.shared.previous() }.keyboardShortcut("g", modifiers: [.command, .shift])
                    .disabled(!ArticleFind.shared.isOpen)
                Button("Use Selection for Find") { if model.current != nil { ArticleFind.shared.useSelection() } }.keyboardShortcut("e")
            }
        }
        CommandMenu("Feed") {
            Button("Refresh All") { Task { await model.refreshAll() } }.keyboardShortcut("r")
            Button("Command Palette") { model.paletteOpen.toggle() }.keyboardShortcut("p")
            Button("Search…") { model.paletteOpen = false; model.searchOpen.toggle() }.keyboardShortcut("k")
            Button("Find in All Articles") { model.paletteOpen = false; model.searchOpen = true }.keyboardShortcut("f", modifiers: [.command, .shift])
            Divider()
            Button("Tidy Up") { model.selection = .tidy }
            if model.briefAvailable {
                Button("Update Today So Far") { model.showBriefAgain(); Task { await model.updateBrief(force: true) } }
            }
            Button("Mark All as Read") { model.markAllRead() }.keyboardShortcut("k", modifiers: [.command, .option])
        }
        CommandMenu("Article") {
            Button("Next") { model.move(1) }.keyboardShortcut(.downArrow, modifiers: [.command])
            Button("Previous") { model.move(-1) }.keyboardShortcut(.upArrow, modifiers: [.command])
            Button("Next Unread") { model.nextUnread() }
            Divider()
            Button("Toggle Star") { model.toggleStar() }.keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Toggle Read") { model.toggleRead() }.keyboardShortcut("u", modifiers: [.command, .shift])
            Button("Tags…") { if model.current != nil { model.tagSheetForArticle = true } }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Close Article (Esc)") { model.closeArticle() }
                .disabled(model.current == nil || model.detail != .article)
            Button("Delete Article (⌫)") { model.deleteArticles() }
                .disabled(model.selectedArticleID == nil)
            Button("Open Original") { model.openInBrowser() }.keyboardShortcut("o")
            Button(model.listeningID != nil && model.listeningID == model.current?.id && !model.listeningPaused ? "Pause Listening" : "Listen")
                { model.toggleListen() }.keyboardShortcut("l", modifiers: [.command, .shift]).disabled(model.current == nil)
            if model.listeningID != nil { Button("Stop Listening") { Listener.shared.stop() } }
            Button(model.showingWeb ? "Show in Reader" : "Show Web Page") { model.toggleWebMode() }.keyboardShortcut("w", modifiers: [.command, .shift])
            if model.canSummarize {
                Button("Key Points") { Task { await model.summarize() } }.keyboardShortcut("k", modifiers: [.command, .shift])
            }
        }
        CommandGroup(after: .toolbar) {
            Toggle("Show Previews", isOn: Binding(get: { model.prefs.showPreviews }, set: { model.prefs.showPreviews = $0 }))
            Toggle("Show Thumbnails", isOn: Binding(get: { model.prefs.showThumbnails }, set: { model.prefs.showThumbnails = $0 }))
            Divider()
            Button(model.sidebarShown ? "Hide Sidebar" : "Show Sidebar") { model.toggleSidebar() }.keyboardShortcut("s", modifiers: [.command, .control])
            Button(model.readingMode ? "Leave Reading Mode" : "Reading Mode") { model.toggleReadingMode() }.keyboardShortcut(".")
            Divider()
            Button("Back") { model.goBack() }.keyboardShortcut("[").disabled(!model.canGoBack)
            Button("Forward") { model.goForward() }.keyboardShortcut("]").disabled(!model.canGoForward)
            Divider()
            if model.briefAvailable { Button("Today So Far") { model.selection = .brief } }
            ForEach([TimeWindow.today, .week, .month], id: \.self) { w in
                Button(w.label) { model.selection = .window(w) }
            }
            Button("Calendar") { model.selection = .calendar }
            Button("Starred") { model.selection = .starred }
        }
    }
}
