// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import SwiftUI

/// Scrolls the article from the keyboard. The reader's scroll view registers itself through
/// `ReaderScrollAnchor`, placed inside its content.
@MainActor
final class ReaderScroller {
    static let shared = ReaderScroller()
    weak var scrollView: NSScrollView?

    enum Step { case line(Int), page(Int), top, bottom }

    /// How far the article is scrolled from its top, in points.
    var offset: Double {
        guard let sv = scrollView, let doc = sv.documentView else { return 0 }
        let clip = sv.contentView
        let maxY = max(0, doc.frame.height - clip.bounds.height)
        return Double(doc.isFlipped ? clip.bounds.origin.y : maxY - clip.bounds.origin.y)
    }

    /// Scroll back to where an article was, once its text is laid out (it arrives a moment after
    /// the article opens). Gives up after two seconds, or when another article opens.
    func restore(_ fromTop: Double, for articleID: Int64, tries: Int = 20) {
        restoring = articleID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.restoring == articleID, let sv = self.scrollView, let doc = sv.documentView else { return }
                let clip = sv.contentView
                let maxY = max(0, doc.frame.height - clip.bounds.height)
                if maxY + 1 < CGFloat(fromTop), tries > 0 { self.restore(fromTop, for: articleID, tries: tries - 1); return }
                let target = min(CGFloat(fromTop), maxY)
                clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: doc.isFlipped ? target : maxY - target))
                sv.reflectScrolledClipView(clip)
                self.restoring = nil
            }
        }
    }
    private var restoring: Int64?

    /// Returns false when there was nowhere to go (already at that end).
    @discardableResult
    func scroll(_ step: Step) -> Bool {
        guard let sv = scrollView, let doc = sv.documentView else { return false }
        let clip = sv.contentView
        let visible = clip.bounds.height
        let maxY = max(0, doc.frame.height - visible)
        let y = clip.bounds.origin.y
        let flipped = doc.isFlipped
        // Work in "distance from the top" so it reads the same whichever way the document is drawn.
        let fromTop = flipped ? y : maxY - y
        var target: CGFloat
        switch step {
        case .line(let n): target = fromTop + CGFloat(n) * 64
        case .page(let n): target = fromTop + CGFloat(n) * max(visible - 80, 80)
        case .top: target = 0
        case .bottom: target = maxY
        }
        target = min(max(target, 0), maxY)
        guard abs(target - fromTop) > 0.5 else { return false }
        let newY = flipped ? target : maxY - target
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: newY))
        }
        sv.reflectScrolledClipView(clip)
        return true
    }
}

/// Drop inside a ScrollView's content to hand that scroll view to `ReaderScroller`.
struct ReaderScrollAnchor: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                if let sv = self?.enclosingScrollView { ReaderScroller.shared.scrollView = sv }
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ v: Anchor, context: Context) {}
}
