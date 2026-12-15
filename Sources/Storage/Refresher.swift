// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import ReaderCore

/// Refresh many feeds with bounded concurrency, writing results to the store.
public enum Refresher {
    public static func refresh(_ feeds: [Feed], store: FeedStore, fetcher: FeedFetcher,
                               concurrency: Int = 6,
                               progress: (@Sendable (_ feedID: Int64, _ loading: Bool) async -> Void)? = nil) async -> Int {
        await withTaskGroup(of: Int.self) { group in
            var it = feeds.makeIterator()
            var total = 0
            func addNext() -> Bool {
                guard let f = it.next() else { return false }
                group.addTask {
                    await progress?(f.id, true)
                    let n = await refreshOne(f, store: store, fetcher: fetcher)
                    await progress?(f.id, false)
                    return n
                }
                return true
            }
            for _ in 0..<concurrency { if !addNext() { break } }
            while let n = await group.next() {
                total += n
                _ = addNext()
            }
            return total
        }
    }

    /// Hosts that answered 429 (too many requests), and when Lento may ask them again.
    static let backoff = Backoff()

    actor Backoff {
        private var until: [String: Date] = [:]
        func allowed(_ host: String) -> Bool { (until[host] ?? .distantPast) <= Date() }
        func hold(_ host: String, for seconds: TimeInterval) { until[host] = Date().addingTimeInterval(seconds) }
    }

    static func refreshOne(_ f: Feed, store: FeedStore, fetcher: FeedFetcher) async -> Int {
        let host = URL(string: f.url)?.host?.lowercased() ?? f.url
        // A site that asked Lento to slow down is left alone for an hour.
        guard await backoff.allowed(host) else { return 0 }
        let h = store.feedConditionalHeaders(f.id)
        do {
            let (result, movedTo) = try await fetcher.refreshUpgrading(url: f.url, etag: h.etag, lastModified: h.lastModified, asBrowser: f.readAsBrowser)
            if let movedTo, movedTo != f.url { try? store.setFeedURL(f.id, movedTo) }
            switch result {
            case .notModified:
                try store.recordFetchSuccess(f.id, etag: nil, lastModified: nil)
                return 0
            case .updated(let parsed, let etag, let lm):
                try store.updateFeedMeta(f.id, parsed: parsed)
                let n = try store.upsertItems(feedID: f.id, items: parsed.items)
                try store.recordFetchSuccess(f.id, etag: etag, lastModified: lm)
                if f.iconURL == nil, let site = parsed.siteURL.flatMap(URL.init(string:)) {
                    let withIcon = await fetcher.withIcon(parsed, base: site)
                    if let icon = withIcon.iconURL { try? store.setFeedIcon(f.id, icon) }
                }
                return n
            }
        } catch {
            let message = (error as? FetchError)?.message ?? error.localizedDescription
            if message.contains("429") { await backoff.hold(host, for: 3600) }
            try? store.recordFetchFailure(f.id, error: (error as? FetchError)?.message ?? error.localizedDescription)
            return 0
        }
    }
}
