// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import Foundation
import Testing
@testable import ReaderCore

/// A network survey of site icons, old way versus new way. Runs only with LENTO_ICON_SURVEY=<file of "site iconURL" lines>.
@Suite struct IconSurvey {
    static func get(_ u: URL) async -> Data? {
        var r = URLRequest(url: u, timeoutInterval: 12)
        r.setValue(UserAgent.feed(), forHTTPHeaderField: "User-Agent")
        guard let (d, resp) = try? await URLSession.shared.data(for: r),
              let h = resp as? HTTPURLResponse, (200..<300).contains(h.statusCode) else { return nil }
        return d
    }

    /// Before: declared icon, then /apple-touch-icon.png, then /favicon.ico; anything NSImage could open counted.
    /// "Shows" means IconCheck sees something in it (a blank one drew as an empty or black square).
    static func old(site: URL, icon: String?) async -> Bool {
        let host = site.host ?? ""
        var c: [URL] = []
        if let icon, let u = URL(string: icon) { c.append(u) }
        c += ["https://\(host)/apple-touch-icon.png", "https://\(host)/favicon.ico"].compactMap(URL.init(string:))
        for u in c {
            guard let d = await get(u), let img = NSImage(data: d), img.size.width >= 8 else { continue }
            return IconCheck.inspect(d) != nil
        }
        return false
    }

    static func new(site: URL, icon: String?) async -> Bool {
        let host = site.host ?? ""
        var c: [URL] = []
        if let icon, let u = URL(string: icon), u.path != "/favicon.ico" { c.append(u) }
        for page in IconCheck.homePages(for: site) {
            if let d = await get(page) { c += HTML.discoverIcons(String(decoding: d.prefix(400_000), as: UTF8.self), baseURL: page).prefix(5) }
            if let h = page.host { c += ["https://\(h)/apple-touch-icon.png", "https://\(h)/favicon.ico"].compactMap(URL.init(string:)) }
        }
        c += ["https://\(host)/apple-touch-icon.png", "https://\(host)/favicon.ico"].compactMap(URL.init(string:))
        for u in c { if let d = await get(u), IconCheck.inspect(d) != nil { return true } }
        return false
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LENTO_ICON_SURVEY"] != nil))
    func survey() async throws {
        let lines = try String(contentsOfFile: ProcessInfo.processInfo.environment["LENTO_ICON_SURVEY"]!, encoding: .utf8)
            .split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        var seen = Set<String>()
        let sites: [(URL, String?)] = lines.compactMap { l in
            guard let s = l.first, let u = URL(string: s), let h = u.host, seen.insert(h).inserted else { return nil }
            let site = URL(string: "https://\(h)/")!
            return (site, l.count > 1 && l[1] != "-" ? l[1] : nil)
        }
        var results: [(String, Bool, Bool)] = []
        await withTaskGroup(of: (String, Bool, Bool).self) { g in
            var it = sites.makeIterator()
            for _ in 0..<12 { if let (s, i) = it.next() { g.addTask { (s.host!, await Self.old(site: s, icon: i), await Self.new(site: s, icon: i)) } } }
            while let r = await g.next() {
                results.append(r)
                if let (s, i) = it.next() { g.addTask { (s.host!, await Self.old(site: s, icon: i), await Self.new(site: s, icon: i)) } }
            }
        }
        let oldMissing = results.filter { !$0.1 }, newMissing = results.filter { !$0.2 }
        print("ICONS sites=\(results.count) missingBefore=\(oldMissing.count) missingAfter=\(newMissing.count)")
        print("ICONS fixed:", results.filter { !$0.1 && $0.2 }.map(\.0).sorted().joined(separator: " "))
        print("ICONS lost:", results.filter { $0.1 && !$0.2 }.map(\.0).sorted().joined(separator: " "))
        print("ICONS still missing:", newMissing.map(\.0).sorted().joined(separator: " "))
        print("ICONS nasa:", results.filter { $0.0.contains("nasa") }.map { "\($0.0) before=\($0.1) after=\($0.2)" })
    }
}
