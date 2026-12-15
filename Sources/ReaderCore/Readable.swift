// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Finds an article's main text in a web page, in the spirit of Readability: look at every likely
/// container, score it by the paragraph text it holds (minus link text), prefer the tightest container
/// that keeps nearly all of it, then strip sharing widgets, related posts and the like.
public enum Readable {
    public struct Result: Equatable, Sendable {
        public var html: String
        public var words: Int
        /// The page is a sign-in, subscription or members-only wall rather than the article.
        public var isWall: Bool
    }

    static let positive = try! NSRegularExpression(pattern: "article|body|content|entry|main|page|post|prose|story|text|blog|rich", options: .caseInsensitive)
    static let negative = try! NSRegularExpression(pattern: "comment|sidebar|footer|related|promo|share|social|nav|menu|newsletter|subscribe|signup|sponsor|advert|\\bad-|-ad\\b|banner|breadcrumb|author-bio|byline|tags|popular|recommend|outbrain|taboola|cookie|modal", options: .caseInsensitive)
    static let wallText = try! NSRegularExpression(pattern: "sign in to (read|continue)|log in to (read|continue)|subscribe to (read|continue)|members[- ]only|become a (member|subscriber)|this (story|article|post) is for (club )?(members|subscribers)|create a free account|already a (member|subscriber)\\?|to continue reading", options: .caseInsensitive)
    static let startTag = try! NSRegularExpression(pattern: "<(article|main|div|section)\\b([^>]*)>", options: .caseInsensitive)
    static let paragraph = try! NSRegularExpression(pattern: "<(p|pre|blockquote|li|h[2-4])\\b[^>]*>([\\s\\S]*?)</\\1>", options: .caseInsensitive)
    static let link = try! NSRegularExpression(pattern: "<a\\b[^>]*>([\\s\\S]*?)</a>", options: .caseInsensitive)

    public static func extract(_ page: String) -> Result {
        let cleaned = HTML.removeElements(["script", "style", "noscript", "nav", "footer", "aside", "form", "svg", "button", "iframe", "template"], from: page)
        let ns = cleaned as NSString
        var candidates: [(range: NSRange, score: Double)] = []
        for m in startTag.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)).prefix(1500) {
            let tag = ns.substring(with: m.range(at: 1)).lowercased()
            let attrs = ns.substring(with: m.range(at: 2))
            let a = HTML.attributes(attrs)
            let marker = [a["class"], a["id"], a["itemprop"], a["role"]].compactMap { $0 }.joined(separator: " ")
            let isArticleBody = (a["itemprop"] ?? "").lowercased() == "articlebody"
            let pos = matches(positive, marker) || tag == "article" || tag == "main" || isArticleBody
            if !pos || (matches(negative, marker) && !isArticleBody) { continue }
            guard let r = balancedRange(of: tag, from: m.range, in: ns) else { continue }
            let inner = ns.substring(with: r)
            var score = textScore(inner)
            if isArticleBody { score *= 1.3 } else if tag == "article" { score *= 1.1 }
            if score > 0 { candidates.append((r, score)) }
        }
        guard let top = candidates.max(by: { $0.score < $1.score }) else { return fallback(cleaned) }
        // Prefer the tightest container that still holds nearly all of the best one's text.
        let tight = candidates
            .filter { NSIntersectionRange($0.range, top.range).length == $0.range.length && $0.score >= top.score * 0.85 }
            .min(by: { $0.range.length < $1.range.length }) ?? top
        var html = ns.substring(with: tight.range)
        html = removeNegativeBlocks(html)
        let words = HTML.plainText(html).split(whereSeparator: { $0.isWhitespace }).count
        if words < 80 { let f = fallback(cleaned); if f.words > words * 2 { return f } }
        return Result(html: html, words: words, isWall: isWall(html, words: words, page: cleaned))
    }

    /// Every reasonably long paragraph, heading and quote in order (the old heuristic).
    static func fallback(_ cleaned: String) -> Result {
        let ns = cleaned as NSString
        var parts: [String] = []
        for m in paragraph.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: m.range(at: 1)).lowercased()
            let inner = ns.substring(with: m.range(at: 2))
            let len = HTML.plainText(inner).count
            if tag == "p" && len < 40 { continue }
            if tag == "li" && len < 60 { continue }
            parts.append("<\(tag)>\(inner)</\(tag)>")
        }
        let html = parts.joined(separator: "\n")
        let words = HTML.plainText(html).split(whereSeparator: { $0.isWhitespace }).count
        return Result(html: html, words: words, isWall: isWall(html, words: words, page: cleaned))
    }

    static func isWall(_ html: String, words: Int, page: String) -> Bool {
        guard words < 250 else { return false }
        return matches(wallText, HTML.plainText(html)) || (words < 60 && matches(wallText, HTML.plainText(page)))
    }

    /// Paragraph words, discounted by how much of the text is links.
    static func textScore(_ html: String) -> Double {
        let ns = html as NSString
        var text = 0.0, linked = 0.0
        for m in paragraph.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let inner = ns.substring(with: m.range(at: 2))
            let t = HTML.plainText(inner)
            guard t.count >= 25 else { continue }
            text += Double(t.count)
            let ins = inner as NSString
            for l in link.matches(in: inner, range: NSRange(location: 0, length: ins.length)) {
                linked += Double(HTML.plainText(ins.substring(with: l.range(at: 1))).count)
            }
        }
        guard text > 0 else { return 0 }
        let density = min(linked / text, 1)
        return text * (1 - density)
    }

    /// The range of an element's inner HTML, matching nested tags of the same name.
    static func balancedRange(of tag: String, from open: NSRange, in ns: NSString) -> NSRange? {
        guard let re = try? NSRegularExpression(pattern: "<(/?)\(tag)\\b[^>]*>", options: .caseInsensitive) else { return nil }
        let start = open.location + open.length
        var depth = 1
        for m in re.matches(in: ns as String, range: NSRange(location: start, length: ns.length - start)) {
            let closing = ns.substring(with: m.range(at: 1)) == "/"
            let selfClosing = ns.substring(with: m.range).hasSuffix("/>")
            if closing { depth -= 1 } else if !selfClosing { depth += 1 }
            if depth == 0 { return NSRange(location: start, length: m.range.location - start) }
        }
        return nil
    }

    /// Drop sharing bars, related posts, newsletter boxes and similar blocks inside the article.
    static func removeNegativeBlocks(_ html: String) -> String {
        var out = html
        for _ in 0..<40 {
            let ns = out as NSString
            var removed = false
            for m in startTag.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                let a = HTML.attributes(ns.substring(with: m.range(at: 2)))
                let marker = [a["class"], a["id"]].compactMap { $0 }.joined(separator: " ")
                guard matches(negative, marker), !matches(positive, marker) || (a["class"] ?? "").contains("share"),
                      let r = balancedRange(of: ns.substring(with: m.range(at: 1)).lowercased(), from: m.range, in: ns) else { continue }
                let end = NSMaxRange(r)
                let closeLen = (ns.substring(from: end) as NSString).range(of: ">").location + 1
                let whole = NSRange(location: m.range.location, length: end - m.range.location + closeLen)
                out = ns.replacingCharacters(in: whole, with: "")
                removed = true
                break
            }
            if !removed { break }
        }
        return out
    }

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// The page's own lead picture (og:image, then twitter:image), resolved against the page.
    public static func leadImage(_ page: String, baseURL: URL?) -> String? {
        let head = String(page.prefix(60_000))
        for key in ["og:image", "og:image:url", "twitter:image", "twitter:image:src"] {
            let pattern = "<meta[^>]+(?:property|name)=[\"']\(NSRegularExpression.escapedPattern(for: key))[\"'][^>]*>"
            guard let r = head.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
            let tag = String(head[r])
            if let raw = HTML.attributes(tag)["content"], !raw.isEmpty,
               let url = ImageURL.resolve(HTML.decodeEntities(raw), bases: [baseURL]) { return url }
        }
        return nil
    }

    /// The page's lead figure: og:image, with the caption of the page's first <figure> when that
    /// figure shows the same picture (or when there is no og:image), e.g. "Photo by X on Unsplash".
    public static func leadFigure(_ page: String, baseURL: URL?) -> (url: String, caption: String?)? {
        let ogRaw = leadImage(page, baseURL: baseURL)
        var caption: String?
        var figureURL: String?
        if let r = page.range(of: "<figure\\b[\\s\\S]{0,6000}?</figure>", options: [.regularExpression, .caseInsensitive]) {
            let fig = String(page[r])
            if let img = fig.range(of: "<img\\b[^>]*>", options: [.regularExpression, .caseInsensitive]),
               let raw = ImageURL.source(HTML.attributes(String(fig[img]))) {
                figureURL = ImageURL.resolve(HTML.decodeEntities(raw), bases: [baseURL])
            }
            if let c = fig.range(of: "<figcaption\\b[\\s\\S]*?</figcaption>", options: [.regularExpression, .caseInsensitive]) {
                let t = HTML.plainText(String(fig[c]))
                if !t.isEmpty, t.count < 300 { caption = t }
            }
        }
        // Site-wide share cards and logos aren't the article's picture.
        let generic = try! NSRegularExpression(pattern: "(logo|og[-_]?image|default|placeholder|social|share[-_]?card|fallback|/themes/|/assets/brand)", options: .caseInsensitive)
        let og = ogRaw.flatMap { matches(generic, URL(string: $0)?.path ?? $0) ? nil : $0 }
        func key(_ s: String?) -> String? { s.flatMap(URL.init(string:)).map { ($0.host ?? "") + $0.path } }
        if let og {
            return (og, figureURL != nil && key(figureURL) == key(og) ? caption : nil)
        }
        return figureURL.map { ($0, caption) }
    }

    // MARK: Cleanup of blocks from a page

    static let chrome = try! NSRegularExpression(pattern: "^(advertisement|sponsored|subscribe|sign up|share|share this|follow us|read more|related|add .{1,40} to google|listen to this (article|story)|\\d+ min(ute)? read|published|updated)\\b", options: .caseInsensitive)

    /// A page's article area usually opens with its own furniture: section link, a repeat of the title,
    /// byline, date, share and ad labels. Drop short blocks before the first real paragraph (pictures stay),
    /// and short ad or sharing labels anywhere.
    public static func trimChrome(_ blocks: [ContentBlock], title: String) -> [ContentBlock] {
        func text(_ b: ContentBlock) -> String? {
            switch b {
            case .heading(let s, _), .paragraph(let s), .quote(let s), .listItem(let s, _), .caption(let s): return s.plain
            default: return nil
            }
        }
        func words(_ s: String) -> Int { s.split(whereSeparator: { $0.isWhitespace }).count }
        let normTitle = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [ContentBlock] = []
        var started = false
        for b in blocks {
            if let t = text(b) {
                let w = words(t)
                if w <= 8 && matches(chrome, t) { continue }
                if !started {
                    if t.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == normTitle { continue }
                    if case .paragraph = b, w >= 15 { started = true } else if w < 15 { continue }
                    else { started = true }
                }
            } else if case .rule = b, !started { continue }
            out.append(b)
        }
        return out.isEmpty ? blocks : out
    }

    /// Pages often repeat things for different layouts: the same picture at two sizes, a caption both
    /// as text and as <figcaption>, a byline twice. Keep one. Also drop stray form labels
    /// (very short paragraphs with no sentence punctuation).
    static func dedupe(_ blocks: [ContentBlock], dropLabels: Bool = true) -> [ContentBlock] {
        func imageKey(_ u: String) -> String {
            let path = (URL(string: u)?.path ?? u).lowercased()
            return path.replacingOccurrences(of: "-\\d+x\\d+(?=\\.[a-z]+$)", with: "", options: .regularExpression)
        }
        func text(_ b: ContentBlock) -> String? {
            switch b {
            case .paragraph(let s), .caption(let s): return s.plain
            default: return nil
            }
        }
        var out: [ContentBlock] = []
        for b in blocks {
            if case .image(let u, _, _) = b, case .image(let prev, _, _)? = out.last, imageKey(u) == imageKey(prev) { continue }
            if let t = text(b) {
                if dropLabels, case .paragraph = b, !t.contains("\n") {
                    let w = t.split(whereSeparator: { $0.isWhitespace }).count
                    if w <= 4, let last = t.trimmingCharacters(in: .whitespaces).last, !".!?:;\"”’)…".contains(last) { continue }
                }
                if let prevText = out.last.flatMap(text), prevText == t {
                    if case .caption = b { out[out.count - 1] = b }   // prefer the caption form
                    continue
                }
            }
            out.append(b)
        }
        return out
    }

    // MARK: Teasers

    static let teaserEnd = try! NSRegularExpression(pattern: "(…|\\.\\.\\.|\\[…\\]|\\[\\.\\.\\.\\]|read more|continue reading|read (the )?(full|rest|entire)( article| story| post)?|keep reading|the post .{0,200} appeared first on .{0,80})\\s*\\W*(\\d*\\s*comments?)?\\s*\\W*$", options: .caseInsensitive)

    /// The feed item is a teaser, not the whole article: short, or ending in an ellipsis or "Read more".
    public static func looksLikeTeaser(_ contentHTML: String) -> Bool {
        let text = HTML.plainText(contentHTML)
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        if words < 120 { return true }
        let tail = String(text.suffix(300))
        return words < 400 && matches(teaserEnd, tail)
    }
}
