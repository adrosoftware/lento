// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import WebKit
import ReaderCore

/// The article's original page. Private by design: a non-persistent data store (no cookies or
/// cache kept between articles) and nothing injected into the page.
struct WebArticleView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15 " + UserAgent.webViewSuffix
        let web = WKWebView(frame: .zero, configuration: config)
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        context.coordinator.loaded = url
        ArticleFind.shared.webView = web
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        web.load(URLRequest(url: url))
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        if ArticleFind.shared.webView === web { ArticleFind.shared.webView = nil }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var loaded: URL? }
}

extension Article {
    /// The original page, when the feed links to one.
    var originalURL: URL? {
        guard let s = url, let u = URL(string: s), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return u
    }
    var domain: String? {
        originalURL?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }
}
