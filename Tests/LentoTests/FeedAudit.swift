// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Not a unit test: `LENTO_AUDIT=1 swift test --filter FeedAudit` fetches every starter feed and
/// writes notes/feed-audit.md, saying which feeds carry whole articles and which need the page.
@Suite struct FeedAudit {
    struct Row: Sendable { var topic, title, url, verdict, detail: String }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LENTO_AUDIT"] == "1"))
    func audit() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Resources/starter-feeds.json"))) as! [String: Any]
        var jobs: [(String, String, String)] = []
        for t in json["topics"] as! [[String: Any]] {
            for f in t["feeds"] as! [[String: Any]] { jobs.append((t["name"] as! String, f["title"] as! String, f["url"] as! String)) }
        }
        let fetcher = FeedFetcher()
        let rows = await withTaskGroup(of: (Int, Row).self) { g in
            for (i, j) in jobs.enumerated() {
                g.addTask { (i, await Self.check(fetcher, topic: j.0, title: j.1, url: j.2)) }
            }
            var out: [(Int, Row)] = []
            for await r in g { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var md = "# Feed audit\n\nWhich starter feeds carry whole articles, checked \(ISO8601DateFormatter().string(from: .now).prefix(10)) on the 3 newest items each.\n"
        md += "Lento's own extractor only; in the app Readability runs too, so pages can come out a little better.\n\n"
        md += "| Topic | Feed | Verdict | Detail |\n|---|---|---|---|\n"
        for r in rows { md += "| \(r.topic) | [\(r.title)](\(r.url)) | \(r.verdict) | \(r.detail) |\n" }
        try md.write(to: root.appendingPathComponent("notes/feed-audit.md"), atomically: true, encoding: .utf8)
    }

    static func check(_ f: FeedFetcher, topic: String, title: String, url: String) async -> Row {
        var row = Row(topic: topic, title: title, url: url, verdict: "", detail: "")
        guard let (data, resp) = try? await f.get(URL(string: url)!), (200..<300).contains(resp.statusCode) else {
            row.verdict = "Feed fails"; row.detail = "no feed"; return row
        }
        guard let feed = try? FeedParser.parse(data, baseURL: resp.url ?? URL(string: url)!) else {
            row.verdict = "Feed fails"; row.detail = "not a feed (\(resp.statusCode))"; return row
        }
        var parts: [String] = []
        var fullInFeed = 0, pageFull = 0, walls = 0, short = 0
        for it in feed.items.prefix(3) {
            let fw = HTML.wordCount(HTML.blocks(it.content))
            let teaser = Readable.looksLikeTeaser(it.content) || fw < 150
            var pw = 0, wall = false
            if teaser, let u = it.url, let r = try? await f.fullArticle(of: u) { pw = r.words; wall = r.isWall }
            if !teaser { fullInFeed += 1; parts.append("\(fw)w") }
            else if wall { walls += 1; parts.append("\(fw)w, wall") }
            else if pw >= max(200, fw * 2) { pageFull += 1; parts.append("\(fw)w → page \(pw)w") }
            else { short += 1; parts.append("\(fw)w, page \(pw)w") }
        }
        let n = max(fullInFeed + pageFull + walls + short, 1)
        row.verdict = fullInFeed * 2 > n ? "Full in feed"
            : (fullInFeed + pageFull) * 2 > n ? "Summary; page gives full"
            : walls * 2 > n ? "Paywall / sign-in"
            : "Short posts (page has no more)"
        row.detail = parts.joined(separator: "; ")
        return row
    }
}

/// `LENTO_REFRESH_CHECK=<file of feed URLs>` refreshes each feed the way the app does (Lento's
/// user agent, then a conditional GET with the ETag it got) and prints what fails and why.
@Suite struct RefreshCheck {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LENTO_REFRESH_CHECK"] != nil))
    func check() async throws {
        let path = ProcessInfo.processInfo.environment["LENTO_REFRESH_CHECK"]!
        let urls = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }
        let f = FeedFetcher()
        let lines = await withTaskGroup(of: String.self) { g in
            for u in urls {
                g.addTask {
                    do {
                        let (first, moved) = try await f.refreshUpgrading(url: u, etag: nil, lastModified: nil)
                        let mv = moved.map { " → \($0)" } ?? ""
                        switch first {
                        case .notModified: return "OK?  \(u) 304 without validators"
                        case .updated(let p, let etag, let lm):
                            do {
                                let again = try await f.refresh(url: moved ?? u, etag: etag, lastModified: lm)
                                if case .notModified = again { return "OK   \(u)\(mv) \(p.items.count) items, 304 on repeat" }
                                return "OK   \(u)\(mv) \(p.items.count) items"
                            } catch { return "FAIL \(u) repeat: \(error)" }
                        }
                    } catch { return "FAIL \(u) | \(error) | \(FetchProblem(raw: "\(error)").message)" }
                }
            }
            var out: [String] = []
            for await l in g { out.append(l) }
            return out.sorted()
        }
        print("REFRESHCHECK\n" + lines.joined(separator: "\n"))
    }
}

/// `LENTO_MAKE_LIBRARY=<urls file>:<folder>` builds a library from real feeds, for timing the
/// app with a big subscription list (not a unit test).
@Suite struct MakeLibrary {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LENTO_MAKE_LIBRARY"] != nil))
    func make() async throws {
        let parts = ProcessInfo.processInfo.environment["LENTO_MAKE_LIBRARY"]!.split(separator: ":").map(String.init)
        let urls = try String(contentsOfFile: parts[0], encoding: .utf8).split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }
        try FileManager.default.createDirectory(atPath: parts[1], withIntermediateDirectories: true)
        let store = try FeedStore(path: parts[1] + "/library.sqlite")
        let f = FeedFetcher()
        let results = await withTaskGroup(of: (String, ParsedFeed?).self) { g in
            for u in urls { g.addTask { (u, try? await { () async throws -> ParsedFeed? in
                if case .updated(let p, _, _) = try await f.refreshUpgrading(url: u, etag: nil, lastModified: nil).0 { return p }
                return nil }()) } }
            var out: [(String, ParsedFeed?)] = []
            for await r in g { out.append(r) }
            return out
        }
        for (u, p) in results {
            let id = try store.addFeed(url: u, parsed: p)
            if let p { _ = try store.upsertItems(feedID: id, items: p.items) }
        }
        print("MADE \(results.count) feeds, \(results.filter { $0.1 != nil }.count) with items")
    }
}
