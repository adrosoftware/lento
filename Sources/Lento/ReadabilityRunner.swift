// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import WebKit
import ReaderCore

/// Runs Mozilla's Readability (Resources/readability/Readability.js, the engine behind Firefox's Reader
/// View) on a page Lento has already downloaded. The page is parsed with DOMParser inside an offscreen,
/// non-persistent web view: its scripts never run and nothing it references is loaded.
@MainActor
final class ReadabilityRunner {
    static let shared = ReadabilityRunner()

    struct Output: Sendable {
        let html: String
        let title: String?
        let byline: String?
        let textLength: Int
    }

    private var webView: WKWebView?
    private var ready: CheckedContinuation<Void, Never>?
    private var isReady = false
    private let loader = Loader()

    static var script: String? {
        guard let url = Bundle.main.url(forResource: "Readability", withExtension: "js", subdirectory: "readability")
                ?? Bundle.main.url(forResource: "Readability", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func view() async -> WKWebView? {
        if let webView, isReady { return webView }
        guard let source = Self.script else { return nil }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        wv.navigationDelegate = loader
        webView = wv
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            loader.done = { c.resume() }
            wv.loadHTMLString("<!DOCTYPE html><html><head></head><body></body></html>", baseURL: nil)
        }
        isReady = true
        return wv
    }

    /// The article in `page`, or nil if Readability finds none or takes longer than `timeout` seconds.
    func parse(page: String, url: String, timeout: Double = 8) async -> Output? {
        guard let wv = await view() else { return nil }
        let js = """
        const doc = new DOMParser().parseFromString(page, "text/html");
        const base = doc.createElement("base"); base.href = url;
        (doc.head || doc.documentElement).prepend(base);
        const r = new Readability(doc, { charThreshold: 400, keepClasses: false }).parse();
        if (!r || !r.content) return null;
        return { html: r.content, title: r.title || "", byline: r.byline || "", length: r.length || 0 };
        """
        let work = Task { @MainActor () -> Output? in
            guard let any = try? await wv.callAsyncJavaScript(js, arguments: ["page": page, "url": url], in: nil, contentWorld: .defaultClient),
                  let d = any as? [String: Any], let html = d["html"] as? String else { return nil }
            return Output(html: html, title: d["title"] as? String, byline: d["byline"] as? String,
                          textLength: (d["length"] as? NSNumber)?.intValue ?? 0)
        }
        let timer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(timeout))
            if !Task.isCancelled { work.cancel(); self.reset() }
        }
        let out = await work.value
        timer.cancel()
        return out
    }

    /// A stuck script: throw the web view away; the next call makes a fresh one.
    private func reset() {
        webView?.stopLoading()
        webView = nil
        isReady = false
    }

    private final class Loader: NSObject, WKNavigationDelegate {
        var done: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done?(); done = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done?(); done = nil }
        // Only the blank page itself may load.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.request.url?.scheme == "about" || action.request.url == nil ? .allow : .cancel
        }
    }
}
