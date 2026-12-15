// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AppKit

/// Puts the window's traffic lights on the middle line of Lento's 52-point top bar, so the three
/// panes' controls and the window buttons read as one continuous bar.
struct TrafficLightAligner: NSViewRepresentable {
    let barHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let v = Watcher()
        v.barHeight = barHeight
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? Watcher)?.barHeight = barHeight
        (nsView as? Watcher)?.align()
    }

    final class Watcher: NSView {
        var barHeight: CGFloat = 52
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let w = window else { return }
            // AppKit lays the title bar out again on many occasions (key changes, sheets, appearance,
            // screens, full screen, restoring); put the buttons back after every one of them.
            for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                         NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didExitFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                         NSWindow.didEndSheetNotification, NSWindow.didChangeScreenNotification,
                         NSWindow.didChangeBackingPropertiesNotification, NSWindow.didDeminiaturizeNotification,
                         NSWindow.didUpdateNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.align() }
                })
            }
            // And whenever the buttons' own container moves or resizes.
            if let container = w.standardWindowButton(.closeButton)?.superview {
                container.postsFrameChangedNotifications = true
                observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: container, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.align() }
                })
            }
            DispatchQueue.main.async { self.align() }
        }

        override func layout() { super.layout(); align() }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); DispatchQueue.main.async { self.align() } }

        private var aligning = false

        func align() {
            guard !aligning else { return }
            aligning = true
            defer { aligning = false }
            guard let w = window, !w.styleMask.contains(.fullScreen),
                  let close = w.standardWindowButton(.closeButton),
                  let container = close.superview?.superview else { return }
            // Make the title bar container as tall as Lento's bar, then centre the buttons in it.
            var f = container.frame
            if f.height != barHeight {
                f.size.height = barHeight
                f.origin.y = w.frame.height - barHeight
                container.frame = f
            }
            for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
                guard let b = w.standardWindowButton(kind) else { continue }
                var bf = b.frame
                bf.origin.y = ((barHeight - bf.height) / 2).rounded()
                bf.origin.x = 22 + CGFloat(i) * 20
                if b.frame != bf { b.frame = bf }
            }
        }
    }
}
