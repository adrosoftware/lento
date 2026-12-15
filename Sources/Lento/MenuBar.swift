// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import SwiftUI

/// Lento's mark for the menu bar: the rounded square with three lines, drawn as a template so
/// macOS tints it for light, dark and tinted menu bars.
enum MenuBarIcon {
    static let image: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            NSColor.black.set()
            let frame = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 15), xRadius: 4.2, yRadius: 4.2)
            frame.lineWidth = 1.5
            frame.stroke()
            // The three lines of the app icon, at their lengths.
            for (y, w) in [(5.6, 9.0), (8.8, 7.0), (12.0, 8.2)] as [(CGFloat, CGFloat)] {
                NSBezierPath(roundedRect: NSRect(x: 4.5, y: y - 0.8, width: w, height: 1.6), xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Lento"
        return img
    }()
}

/// What the menu bar shows, kept apart from AppModel so its many changes don't rebuild scenes.
@MainActor @Observable final class MenuBarState {
    static let shared = MenuBarState()
    struct Item: Equatable { let id: Int64; let feedID: Int64; let title: String }
    var shown = Prefs.load().menuBarIcon
    var unread = 0
    var count = 0
    var items: [Item] = []
    @ObservationIgnored var onToggle: ((Bool) -> Void)?
}

struct MenuBarLabel: View {
    let count: Int

    var body: some View {
        if count > 0 {
            HStack(spacing: 3) {
                Image(nsImage: MenuBarIcon.image)
                Text(count > 999 ? "999+" : "\(count)")
            }
        } else {
            Image(nsImage: MenuBarIcon.image)
        }
    }
}

/// The menu under the menu bar icon: open Lento, what's unread, refresh, settings, quit.
struct MenuBarMenu: View {
    @Environment(AppModel.self) var model
    @Environment(\.openWindow) private var openWindow
    let state: MenuBarState

    var body: some View {
        Button("Open Lento") { bringForward() }
        Divider()
        let n = state.unread
        Text(n == 0 ? "All caught up" : n == 1 ? "1 unread article" : "\(n) unread articles")
        ForEach(state.items, id: \.id) { a in
            Button(a.title) {
                bringForward()
                model.openFromNotification(["feed": Int(a.feedID), "article": Int(a.id)])
            }
        }
        Divider()
        Button("Refresh All") { Task { await model.refreshAll() } }
        Button("Settings…") { bringForward(); model.settingsOpen = true }
        Divider()
        Button("Quit Lento") { NSApp.terminate(nil) }
    }

    /// Shows the main window, opening it again if it was closed, on the current Space.
    private func bringForward() {
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" || $0.title == AppPaths.appName }), w.canBecomeMain {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate()
    }
}
