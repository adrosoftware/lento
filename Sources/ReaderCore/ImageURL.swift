// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Finding and resolving picture URLs in feed HTML, which is full of relative paths, lazy-load
/// attributes and srcsets.
public enum ImageURL {
    /// Attributes lazy-loading scripts put the real picture in, checked before `src` (which is
    /// often a placeholder when one of these is present).
    static let lazySrc = ["data-src", "data-original", "data-lazy-src", "data-url"]
    static let lazySrcset = ["data-srcset", "data-lazy-srcset", "srcset"]

    /// The best candidate in a srcset: the widest `w`, else the highest `x`, else the first.
    public static func best(srcset: String) -> String? {
        var bestURL: String?, bestScore = -1.0
        // Candidates are separated by commas followed by whitespace; URLs may contain commas.
        let parts = srcset.components(separatedBy: CharacterSet(charactersIn: ",")).reduce(into: [String]()) { acc, piece in
            if let last = acc.last, !piece.hasPrefix(" "), !piece.hasPrefix("\n"), last.split(separator: " ").count == 1 {
                acc[acc.count - 1] = last + "," + piece
            } else {
                acc.append(piece)
            }
        }
        for c in parts {
            let f = c.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0.isWhitespace })
            guard let u = f.first, !u.hasPrefix("data:") else { continue }
            var score = 1.0
            if f.count > 1 {
                let d = f[1].lowercased()
                if d.hasSuffix("w"), let v = Double(d.dropLast()) { score = v }
                else if d.hasSuffix("x"), let v = Double(d.dropLast()) { score = v * 1000 }
            }
            if score > bestScore { bestScore = score; bestURL = String(u) }
        }
        return bestURL
    }

    /// The picture an <img> (or <source>) really shows, before resolving.
    public static func source(_ a: [String: String]) -> String? {
        for k in lazySrc { if let v = a[k], usable(v) { return v } }
        for k in lazySrcset { if let v = a[k], let b = best(srcset: v), usable(b) { return b } }
        if let v = a["src"], usable(v) { return v }
        return nil
    }

    static func usable(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && !t.hasPrefix("data:") && !t.hasPrefix("javascript:") && !t.hasPrefix("about:")
    }

    /// Resolve `raw` against the first usable base (entry link, then site, then feed URL), fixing
    /// protocol-relative URLs, spaces and other characters URL(string:) rejects, and upgrading
    /// http to https (plain-http pictures are blocked by App Transport Security anyway).
    public static func resolve(_ raw: String, bases: [URL?]) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard usable(s) else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        s = encode(s)
        let base = bases.compactMap { $0 }.first { ($0.scheme ?? "").hasPrefix("http") }
        guard let u = URL(string: s, relativeTo: base)?.absoluteURL,
              let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https", u.host != nil else { return nil }
        return upgrade(u.absoluteString)
    }

    /// A second guess for a path-relative picture that failed: the same path from the site's root.
    /// `img/a.jpg` in a post at /blog/2020/post resolves to /blog/2020/img/a.jpg; many sites mean /img/a.jpg.
    public static func rootRetry(_ raw: String, bases: [URL?]) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard usable(s), !s.hasPrefix("/"), !s.contains("://"),
              let base = bases.compactMap({ $0 }).first(where: { $0.host != nil }),
              let host = base.host else { return nil }
        var path = s
        while path.hasPrefix("../") { path.removeFirst(3) }
        if path.hasPrefix("./") { path.removeFirst(2) }
        let port = base.port.map { ":\($0)" } ?? ""
        let retry = upgrade("https://\(host)\(port)/" + encode(path))
        return retry == resolve(raw, bases: bases) ? nil : retry
    }

    public static func upgrade(_ s: String) -> String {
        s.lowercased().hasPrefix("http://") ? "https://" + s.dropFirst(7) : s
    }

    /// A bigger copy of a picture when the address says which size it is (CDNs that resize on the
    /// fly, WordPress's -WxH copies). Returns nil when there's nothing to gain.
    public static func larger(_ s: String) -> String? {
        guard let u = URL(string: s), let host = u.host?.lowercased() else { return nil }
        func swap(_ pattern: String, _ template: String, below: Int) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let r = Range(m.range(at: 1), in: s), let n = Int(s[r]), n < below else { return nil }
            return re.stringByReplacingMatches(in: s, range: m.range, withTemplate: template)
        }
        if host.hasSuffix("ichef.bbci.co.uk") {
            // https://ichef.bbci.co.uk/ace/standard/240/cpsprodpb/... and /news/240/cpsprodpb/...
            return swap(#"/(\d{2,4})/(cpsprodpb|branded_news|branded_sport)"#, "/976/$2", below: 976)
        }
        if host.hasSuffix("substackcdn.com") { return swap(#"w_(\d+)"#, "w_1200", below: 1200) }
        if host.hasSuffix("medium.com") {
            return swap(#"resize:fit:(\d+)"#, "resize:fit:1400", below: 1400) ?? swap(#"/max/(\d+)/"#, "/max/1400/", below: 1400)
        }
        if host.hasSuffix("wp.com") || u.path.contains("/wp-content/") {
            if let q = swap(#"[?&]w=(\d+)"#, "", below: 1200) {
                let sep = q.contains("?") ? "&" : "?"
                return q + sep + "w=1200"
            }
            // WordPress keeps the original next to its -300x200 copies.
            if let re = try? NSRegularExpression(pattern: #"-\d{2,4}x\d{2,4}(\.(jpe?g|png|webp|gif))"#, options: .caseInsensitive),
               re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil {
                return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1")
            }
        }
        return nil
    }

    /// Percent-encode what feeds leave raw (spaces, non-ASCII, quotes) without double-encoding.
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "#%")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Whether two addresses are the same picture at different sizes: same file name once size marks
    /// (BBC's /976/, WordPress's -1024x768, query strings) are set aside.
    public static func same(_ a: String, _ b: String) -> Bool {
        func stem(_ s: String) -> String? {
            guard let u = URL(string: s) else { return nil }
            var name = u.lastPathComponent.lowercased()
            // photo.jpg.webp, photo.png: drop every picture extension.
            while let dot = name.lastIndex(of: "."), ["jpg", "jpeg", "png", "webp", "gif", "avif", "heic"].contains(String(name[name.index(after: dot)...])) {
                name = String(name[..<dot])
            }
            if let r = name.range(of: #"-\d{2,5}x\d{2,5}$"#, options: .regularExpression) { name.removeSubrange(r) }
            if name.hasSuffix("-scaled") { name.removeLast(7) }
            return name.count >= 4 ? name : nil
        }
        if a == b { return true }
        guard let x = stem(a), let y = stem(b) else { return false }
        return x == y
    }
}
