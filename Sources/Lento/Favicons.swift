// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AppKit
import ReaderCore

/// Feed favicons, fetched from the feed's own site and cached on disk, keyed by host.
/// No third-party icon services: the feed's declared icon, the icons the site's home page declares
/// (largest first), then the usual /apple-touch-icon.png and /favicon.ico.
/// Blank or near-invisible icons (NASA's /favicon.ico is 16 transparent pixels) are skipped.
/// Icons are kept a week, then fetched again in the background.
@MainActor @Observable
final class Favicons {
    static let shared = Favicons()

    private(set) var images: [String: NSImage] = [:]
    /// Hosts whose icon is a dark mark on a clear background: drawn on a light tile so it shows on dark.
    private(set) var darkInk: Set<String> = []
    @ObservationIgnored private var tried: Set<String> = []
    nonisolated static let maxAge: TimeInterval = 7 * 86_400

    private var folder: URL {
        let u = AppPaths.support.appendingPathComponent("Icons")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func key(siteURL: String?, feedURL: String?) -> String? {
        for s in [siteURL, feedURL] {
            if let s, let h = URL(string: s)?.host?.lowercased() {
                return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
            }
        }
        return nil
    }

    func needsTile(siteURL: String?, feedURL: String?) -> Bool {
        Self.key(siteURL: siteURL, feedURL: feedURL).map(darkInk.contains) ?? false
    }

    func image(iconURL: String?, siteURL: String?, feedURL: String?) -> NSImage? {
        guard let key = Self.key(siteURL: siteURL, feedURL: feedURL) else { return nil }
        if let img = images[key] { return img }
        if !tried.contains(key) {
            tried.insert(key)
            let file = folder.appendingPathComponent(key + ".png")
            let site = siteURL.flatMap(URL.init(string:)) ?? URL(string: feedURL ?? "").flatMap { URL(string: "https://\($0.host ?? key)/") }
            Task.detached(priority: .utility) {
                if let data = try? Data(contentsOf: file), let look = Self.inspect(data) {
                    await MainActor.run { self.keep(key, look) }
                    let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? 0
                    if age < Self.maxAge { return }
                }
                await self.fetch(key: key, iconURL: iconURL, site: site, file: file)
            }
        }
        return nil
    }

    /// Forget a site's icon and look for it again.
    func refresh(siteURL: String?, feedURL: String?, iconURL: String?) {
        guard let key = Self.key(siteURL: siteURL, feedURL: feedURL) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(key + ".png"))
        images[key] = nil; darkInk.remove(key); tried.remove(key)
        _ = image(iconURL: iconURL, siteURL: siteURL, feedURL: feedURL)
    }

    private func keep(_ key: String, _ look: Look) {
        images[key] = look.image
        if look.darkInk { darkInk.insert(key) } else { darkInk.remove(key) }
    }

    nonisolated private func fetch(key: String, iconURL: String?, site: URL?, file: URL) async {
        let host = site?.host ?? key
        var candidates: [URL] = []
        // A declared icon first, unless it is only the /favicon.ico guess made when the feed was added.
        if let s = iconURL, let u = URL(string: s), u.path != "/favicon.ico" { candidates.append(u) }
        for page in site.map(IconCheck.homePages) ?? [] {
            if let (data, _) = await Self.get(page, accept: "text/html") {
                candidates += HTML.discoverIcons(String(decoding: data.prefix(400_000), as: UTF8.self), baseURL: page).prefix(5)
            }
            if let h = page.host {
                candidates += ["https://\(h)/apple-touch-icon.png", "https://\(h)/favicon.ico"].compactMap(URL.init(string:))
            }
        }
        candidates += ["https://\(host)/apple-touch-icon.png", "https://\(host)/favicon.ico"].compactMap(URL.init(string:))
        var seen = Set<URL>()
        for u in candidates where seen.insert(u).inserted {
            guard let (data, _) = await Self.get(u, accept: "image/*"), let look = Self.inspect(data), let png = look.png else { continue }
            try? png.write(to: file)
            await MainActor.run { self.keep(key, look) }
            return
        }
    }

    nonisolated private static func get(_ u: URL, accept: String) async -> (Data, HTTPURLResponse)? {
        var req = URLRequest(url: u, timeoutInterval: 12)
        req.setValue(UserAgent.feed(), forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return (data, http)
    }

    typealias Look = IconCheck.Look
    nonisolated static func inspect(_ data: Data) -> Look? { IconCheck.inspect(data) }

    func clear() {
        images = [:]; darkInk = []; tried = []
        try? FileManager.default.removeItem(at: folder)
    }
}

/// A feed's favicon, or a letter tile in Phi greys while it loads or when the site has none.
struct FeedIcon: View {
    @Environment(\.theme) var t
    let iconURL: String?
    var siteURL: String? = nil
    var feedURL: String? = nil
    let title: String
    var size: CGFloat = Tok.Size.sideIcon
    var onSide = false

    var body: some View {
        let px = t.s(size)
        let corner = px * 0.22
        Group {
            if let img = Favicons.shared.image(iconURL: iconURL, siteURL: siteURL, feedURL: feedURL) {
                if Favicons.shared.needsTile(siteURL: siteURL, feedURL: feedURL) {
                    // A dark mark on a clear ground: give it a light tile so it never vanishes on a dark sidebar.
                    ZStack {
                        RoundedRectangle(cornerRadius: corner).fill(Color.white)
                        Image(nsImage: img).resizable().interpolation(.high).scaledToFit().padding(px * 0.12)
                    }
                } else {
                    Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: corner).fill(onSide ? t.side.well : t.p.border)
                    Text(String(title.trimmingCharacters(in: .whitespaces).first ?? "•").uppercased())
                        .font(.system(size: px * 0.56, weight: .semibold))
                        .foregroundStyle(onSide ? t.side.muted : t.p.textMuted)
                }
            }
        }
        .frame(width: px, height: px)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }
}
