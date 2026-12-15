// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Text with inline formatting kept from the HTML: links, bold, italic and inline code.
public struct Inline: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public var text: AttributedString
    public init(_ text: AttributedString) { self.text = text }
    public init(stringLiteral s: String) { text = AttributedString(s) }
    public var plain: String { String(text.characters) }
    public var description: String { plain }
}

/// A block of reader content.
public enum ContentBlock: Hashable, Sendable {
    case heading(Inline, level: Int)
    case paragraph(Inline)
    case quote(Inline)
    /// `number` is set for items of an ordered list.
    case listItem(Inline, number: Int? = nil)
    case code(String)
    case caption(Inline)
    /// `fallback` is a second guess tried if `url` fails to load (see ImageURL.rootRetry).
    case image(url: String, alt: String, fallback: String? = nil)
    case embed(url: String)
    case rule
    /// A real data table (layout tables are flattened to paragraphs). `header`: the first row is headings.
    case table(rows: [[Inline]], header: Bool)
    /// An empty paragraph holding only a line break (`<p><br></p>`): a stanza or section gap.
    /// Normalize turns runs of verse lines between gaps into stanzas and removes the gaps.
    case gap
}

/// Small, dependency-free HTML helpers. Not a full parser — good enough for feeds.
public enum HTML {
    private static let tagRegex = try! NSRegularExpression(pattern: "<(/?)([a-zA-Z][a-zA-Z0-9:-]*)([^>]*)>|<!--[\\s\\S]*?-->|<![^>]*>", options: [])
    private static let attrRegex = try! NSRegularExpression(pattern: "([a-zA-Z_:][a-zA-Z0-9_:.-]*)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", options: [])

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "copy": "©", "reg": "®", "trade": "™",
        "laquo": "«", "raquo": "»", "middot": "·", "bull": "•", "eacute": "é",
        "egrave": "è", "aacute": "á", "iacute": "í", "oacute": "ó", "uacute": "ú",
        "ntilde": "ñ", "uuml": "ü", "ouml": "ö", "auml": "ä", "szlig": "ß", "deg": "°",
        "times": "×", "euro": "€", "pound": "£", "thinsp": " ", "ensp": " ", "emsp": " ",
        "zwj": "", "zwnj": "", "shy": "",
    ]

    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") {
                let name = String(s[s.index(after: i)..<semi])
                var rep: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    if let v = UInt32(name.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                } else if name.hasPrefix("#") {
                    if let v = UInt32(name.dropFirst()), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                } else {
                    rep = entities[name]
                }
                if let rep {
                    out += rep
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(c)
            i = s.index(after: i)
        }
        return out
    }

    public static func collapseWhitespace(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Strip tags (and script/style contents), decode entities, collapse whitespace.
    public static func plainText(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else { return collapseWhitespace(html) }
        var text = ""
        var skip = 0
        tokenize(html) { token in
            switch token {
            case .text(let t): if skip == 0 { text += t }
            case .open(let name, _, _):
                if skipTags.contains(name) { skip += 1 }
                else if blockTags.contains(name) || name == "br" { text += " " }
            case .close(let name):
                if skipTags.contains(name) { skip = max(0, skip - 1) }
                else if blockTags.contains(name) { text += " " }
            }
        }
        return collapseWhitespace(decodeEntities(text))
    }

    /// First ~`limit` characters of plain text, cut at a word.
    public static func preview(_ html: String, limit: Int = 220) -> String {
        let t = plainText(html)
        guard t.count > limit else { return t }
        let cut = t.prefix(limit)
        if let sp = cut.lastIndex(of: " ") { return String(cut[..<sp]) + "…" }
        return String(cut) + "…"
    }

    public static func wordCount(_ blocks: [ContentBlock]) -> Int {
        blocks.reduce(0) { n, b in
            switch b {
            case .heading(let s, _), .paragraph(let s), .quote(let s), .listItem(let s, _), .caption(let s):
                return n + s.plain.split(whereSeparator: { $0.isWhitespace }).count
            case .code(let s):
                return n + s.split(whereSeparator: { $0.isWhitespace }).count
            case .table(let rows, _):
                return n + rows.joined().reduce(0) { $0 + $1.plain.split(whereSeparator: { $0.isWhitespace }).count }
            default: return n
            }
        }
    }

    // MARK: Tokenizer

    enum Token {
        case text(String)
        case open(String, attrs: String, selfClosing: Bool)
        case close(String)
    }

    static let skipTags: Set<String> = ["script", "style", "noscript", "svg", "head", "template", "form", "button", "select", "textarea", "object"]
    static let blockTags: Set<String> = ["p", "div", "section", "article", "main", "header", "footer", "aside", "nav",
                                         "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "li", "ul", "ol", "pre",
                                         "figure", "figcaption", "table", "tr", "td", "th", "hr", "dl", "dt", "dd", "body", "html"]

    static func tokenize(_ html: String, _ visit: (Token) -> Void) {
        let ns = html as NSString
        var last = 0
        for m in tagRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last {
                visit(.text(ns.substring(with: NSRange(location: last, length: m.range.location - last))))
            }
            last = m.range.location + m.range.length
            guard m.range(at: 2).location != NSNotFound else { continue } // comment / doctype
            let name = ns.substring(with: m.range(at: 2)).lowercased()
            let attrs = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : ""
            if ns.substring(with: m.range(at: 1)) == "/" {
                visit(.close(name))
            } else {
                visit(.open(name, attrs: attrs, selfClosing: attrs.hasSuffix("/")))
            }
        }
        if last < ns.length { visit(.text(ns.substring(from: last))) }
    }

    public static func attributes(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        let ns = raw as NSString
        for m in attrRegex.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: m.range(at: 1)).lowercased()
            var val = ""
            for g in 3...5 where m.range(at: g).location != NSNotFound {
                val = ns.substring(with: m.range(at: g)); break
            }
            out[key] = decodeEntities(val)
        }
        return out
    }

    // MARK: Blocks for the reader

    /// Images this small, or from these hosts, are tracking pixels, not pictures.
    static let trackerHosts = ["feeds.feedburner.com", "pixel.wp.com", "stats.wordpress.com", "pixel.quantserve.com",
                               "www.google-analytics.com", "mf.feeds.reuters.com", "feedads.g.doubleclick.net"]

    static func isTracker(_ a: [String: String], _ url: String) -> Bool {
        if let w = a["width"].flatMap(Double.init), w <= 2 { return true }
        if let h = a["height"].flatMap(Double.init), h <= 2 { return true }
        let host = URL(string: url)?.host ?? ""
        return trackerHosts.contains(host)
    }

    /// Turn article HTML into reader blocks. Keeps line breaks (poetry), links, bold and italic; drops
    /// inline styles, scripts and tracking pixels; resolves relative links and images against `baseURL`.
    public static func blocks(_ html: String, baseURL: URL? = nil, fallbackBases: [URL?] = []) -> [ContentBlock] {
        let bases = [baseURL] + fallbackBases
        if !html.contains("<") { return PlainText.blocks(decodeEntities(html)) }
        var blocks: [ContentBlock] = []
        var buf = AttributedString()
        var lastWasSpace = true          // at the start of a line: drop leading whitespace
        var preBuf = ""
        var skip = 0, pre = 0, heading = 0, quote = 0, listItem = 0, caption = 0
        var bold = 0, italic = 0, code = 0
        var links: [URL?] = []
        var lists: [Int?] = []           // nil for <ul>, the running number for <ol>
        var itemNumber: Int?
        var inPicture = 0, noscript = 0
        var pictureSource: String?
        var sup = 0, sub = 0
        var preVerse = false
        // Tables: cells are collected as blocks; a table of short text cells becomes a .table.
        var tableDepth = 0, tableStart = 0, cellStart = 0, tableIsLayout = false, tableHeader = false
        var rows: [[Inline]] = []

        func append(_ raw: String) {
            var out = ""
            for c in raw {
                if c.isWhitespace {
                    if !lastWasSpace { out.append(" "); lastWasSpace = true }
                } else {
                    out.append(c); lastWasSpace = false
                }
            }
            guard !out.isEmpty else { return }
            if sup > 0 || sub > 0 { out = PlainText.script(out, up: sup > 0) }
            var piece = AttributedString(out)
            var intent: InlinePresentationIntent = []
            if bold > 0 { intent.insert(.stronglyEmphasized) }
            if italic > 0 { intent.insert(.emphasized) }
            if code > 0 { intent.insert(.code) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if let l = links.last ?? nil { piece.link = l }
            buf.append(piece)
        }

        func lineBreak() {
            // Two breaks in a row end the paragraph (feeds that use <br><br> instead of <p>).
            if buf.characters.last == "\n" { flush(); return }
            // Trim the space before the break so poems keep clean line ends.
            if buf.characters.last == " " { buf.characters.removeLast() }
            buf.append(AttributedString("\n"))
            lastWasSpace = true
        }

        func trimmed(_ a: AttributedString) -> AttributedString {
            var a = a
            while let c = a.characters.first, c.isWhitespace { a.characters.removeFirst() }
            while let c = a.characters.last, c.isWhitespace { a.characters.removeLast() }
            return a
        }

        func flush() {
            if pre > 0 {
                let t = decodeEntities(preBuf).trimmingCharacters(in: .newlines)
                preBuf = ""
                guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                if preVerse || PlainText.isVersePre(t) {
                    // Poems set in <pre> (Raven Shelf marks them data-verse): stanzas, not code.
                    for stanza in t.replacingOccurrences(of: "\n[ \t]*\n", with: "\u{1E}", options: .regularExpression).split(separator: "\u{1E}") {
                        let lines = stanza.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        if !lines.isEmpty { blocks.append(.paragraph(Inline(AttributedString(lines.joined(separator: "\n"))))) }
                    }
                } else {
                    blocks.append(.code(t))
                }
                return
            }
            let hadBreak = buf.characters.contains("\n")
            let t = Inline(trimmed(buf))
            buf = AttributedString(); lastWasSpace = true
            guard !t.plain.isEmpty else {
                if hadBreak, heading == 0, caption == 0, listItem == 0, blocks.last != .gap { blocks.append(.gap) }
                return
            }
            if heading > 0 { blocks.append(.heading(t, level: heading)) }
            else if caption > 0 { blocks.append(.caption(t)) }
            else if listItem > 0 { blocks.append(.listItem(t, number: itemNumber)) }
            else if quote > 0 { blocks.append(.quote(t)) }
            else { blocks.append(.paragraph(t)) }
        }

        tokenize(html) { token in
            switch token {
            case .text(let t):
                guard skip == 0, noscript == 0 else { return }
                if pre > 0 { preBuf += t } else { append(decodeEntities(t)) }
            case .open(let rawName, let attrs, let selfClosing):
                // AMP pages use <amp-img> for pictures.
                let name = rawName == "amp-img" ? "img" : rawName
                // Lazy-loading pages keep the real picture in <noscript> when the <img> before it has
                // only a placeholder: read pictures there (nothing else), unless the same one was kept.
                if name == "noscript", skip == 0, !selfClosing { noscript += 1; return }
                if noscript > 0 {
                    guard name == "img", skip == 0 else { return }
                    let a = attributes(attrs)
                    if let raw = ImageURL.source(a), let url = ImageURL.resolve(raw, bases: bases), !isTracker(a, url),
                       !blocks.suffix(2).contains(where: { if case .image(let u, _, _) = $0 { ImageURL.same(u, url) } else { false } }) {
                        flush()
                        blocks.append(.image(url: url, alt: a["alt"] ?? "", fallback: ImageURL.rootRetry(raw, bases: bases)))
                    }
                    return
                }
                if skipTags.contains(name) { if !selfClosing { skip += 1 }; return }
                guard skip == 0 else { return }
                switch name {
                case "br": if pre > 0 { preBuf += "\n" } else { lineBreak() }
                case "source":
                    // <picture><source srcset=…><img …></picture>: remember the best source for the <img>.
                    if inPicture > 0, pictureSource == nil, let raw = ImageURL.source(attributes(attrs)) { pictureSource = raw }
                case "picture": inPicture += 1; pictureSource = nil
                case "img":
                    let a = attributes(attrs)
                    if isEmojiImage(a) { append(a["alt"] ?? ""); return }
                    if let raw = ImageURL.source(a) ?? pictureSource, let url = ImageURL.resolve(raw, bases: bases), !isTracker(a, url) {
                        flush()
                        blocks.append(.image(url: url, alt: a["alt"] ?? "", fallback: ImageURL.rootRetry(raw, bases: bases)))
                    }
                    pictureSource = nil
                case "iframe", "video", "audio":
                    let a = attributes(attrs)
                    flush()
                    if let src = a["src"] { blocks.append(.embed(url: FeedParser.resolve(src, baseURL))) }
                    if name == "iframe" && !selfClosing { skip += 1 }
                case "a":
                    let href = attributes(attrs)["href"] ?? ""
                    let ok = !href.isEmpty && !href.lowercased().hasPrefix("javascript:") && !href.hasPrefix("#")
                    links.append(ok ? URL(string: FeedParser.resolve(href, baseURL)) : nil)
                case "b", "strong": bold += 1
                case "i", "em", "cite": italic += 1
                case "code", "kbd", "samp": if pre == 0 { code += 1 }
                case "h1", "h2", "h3", "h4", "h5", "h6":
                    flush(); heading = Int(name.dropFirst()) ?? 2
                case "pre":
                    flush(); pre += 1
                    let a = attributes(attrs)
                    preVerse = a["data-verse"] != nil || (a["class"] ?? "").range(of: "verse|poem|poetry", options: [.regularExpression, .caseInsensitive]) != nil
                case "blockquote": flush(); quote += 1
                case "figcaption": flush(); caption += 1
                case "ul": flush(); lists.append(nil)
                case "ol":
                    flush()
                    let start = attributes(attrs)["start"].flatMap(Int.init) ?? 1
                    lists.append(start - 1)
                case "li":
                    flush(); listItem += 1
                    if let n = lists.last ?? nil {
                        lists[lists.count - 1] = n + 1
                        itemNumber = n + 1
                    } else {
                        itemNumber = nil
                    }
                case "hr": flush(); blocks.append(.rule)
                case "sup": sup += 1
                case "sub": sub += 1
                case "table":
                    flush(); tableDepth += 1
                    if tableDepth == 1 { tableStart = blocks.count; rows = []; tableIsLayout = false; tableHeader = false }
                    else { tableIsLayout = true }
                case "tr": flush(); if tableDepth == 1 { rows.append([]) }
                case "td", "th":
                    flush(); cellStart = blocks.count
                    if name == "th" && rows.count == 1 { tableHeader = true }
                default:
                    if blockTags.contains(name) { flush() }
                }
            case .close(let name):
                if name == "noscript", noscript > 0 { noscript -= 1; return }
                if noscript > 0 { return }
                if skipTags.contains(name) || name == "iframe" { skip = max(0, skip - 1); return }
                guard skip == 0 else { return }
                switch name {
                case "a": if !links.isEmpty { links.removeLast() }
                case "picture": inPicture = max(0, inPicture - 1); pictureSource = nil
                case "b", "strong": bold = max(0, bold - 1)
                case "i", "em", "cite": italic = max(0, italic - 1)
                case "code", "kbd", "samp": if pre == 0 { code = max(0, code - 1) }
                case "h1", "h2", "h3", "h4", "h5", "h6": flush(); heading = 0
                case "pre": flush(); pre = max(0, pre - 1)
                case "blockquote": flush(); quote = max(0, quote - 1)
                case "figcaption": flush(); caption = max(0, caption - 1)
                case "li": flush(); listItem = max(0, listItem - 1)
                case "ul", "ol": flush(); if !lists.isEmpty { lists.removeLast() }
                case "sup": sup = max(0, sup - 1)
                case "sub": sub = max(0, sub - 1)
                case "td", "th":
                    flush()
                    guard tableDepth == 1, !rows.isEmpty, cellStart <= blocks.count else { break }
                    var parts: [Inline] = []
                    for b in blocks[cellStart...] {
                        if case .paragraph(let t) = b, t.plain.split(separator: " ").count <= 30 { parts.append(t) } else { tableIsLayout = true }
                    }
                    var cell = AttributedString()
                    for (i, p) in parts.enumerated() { if i > 0 { cell.append(AttributedString(" ")) }; cell.append(p.text) }
                    rows[rows.count - 1].append(Inline(cell))
                case "table":
                    flush()
                    if tableDepth == 1 {
                        let real = rows.filter { !$0.isEmpty }
                        let cols = real.map(\.count).max() ?? 0
                        if !tableIsLayout, real.count >= 2, cols >= 2, tableStart <= blocks.count {
                            blocks.removeSubrange(tableStart...)
                            blocks.append(.table(rows: real, header: tableHeader))
                        }
                    }
                    tableDepth = max(0, tableDepth - 1)
                default:
                    if blockTags.contains(name) { flush() }
                }
            }
        }
        flush()
        return blocks
    }

    /// Emoji drawn as pictures (WordPress's s.w.org emoji, Twemoji, `class="emoji"`): use the character.
    static func isEmojiImage(_ a: [String: String]) -> Bool {
        let cls = (a["class"] ?? "").lowercased(), src = (a["src"] ?? "").lowercased()
        guard let alt = a["alt"], !alt.isEmpty, alt.count <= 3 else { return false }
        if cls.contains("emoji") || cls.contains("wp-smiley") || src.contains("/emoji/") || src.contains("twemoji") { return true }
        return alt.unicodeScalars.allSatisfy { $0.properties.isEmojiPresentation || $0.properties.isEmoji && $0.value > 0x2000 }
    }

    /// The first real picture in some HTML (no tracking pixels, no data: URLs).
    public static func firstImage(_ html: String, baseURL: URL?, fallbackBases: [URL?] = []) -> String? {
        guard html.contains("<img") || html.contains("<IMG") else { return nil }
        var found: String?
        tokenize(String(html.prefix(20_000))) { token in
            guard found == nil, case .open(let name, let attrs, _) = token, name == "img" else { return }
            let a = attributes(attrs)
            guard let raw = ImageURL.source(a), let url = ImageURL.resolve(raw, bases: [baseURL] + fallbackBases) else { return }
            if !isTracker(a, url) { found = url }
        }
        return found
    }

    // MARK: Discovery

    /// Feed URLs advertised in an HTML page's <link rel="alternate">.
    public static func discoverFeedLinks(_ html: String, baseURL: URL) -> [URL] {
        var out: [URL] = []
        tokenize(html) { token in
            guard case .open(let name, let attrs, _) = token, name == "link" else { return }
            let a = attributes(attrs)
            let rel = (a["rel"] ?? "").lowercased()
            let type = (a["type"] ?? "").lowercased()
            guard rel.contains("alternate"),
                  type.contains("rss") || type.contains("atom") || type.contains("feed+json") || type.contains("json"),
                  let href = a["href"], let u = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }
            if !out.contains(u) { out.append(u) }
        }
        return out
    }

    /// Best icon advertised by a page (apple-touch-icon > icon), if any.
    public static func discoverIcon(_ html: String, baseURL: URL) -> URL? {
        discoverIcons(html, baseURL: baseURL).first
    }

    /// Every icon a page declares, best first: touch icons and PNG/ICO icons by size (largest first),
    /// then SVG and mask icons. A 16 px favicon comes last but still comes.
    public static func discoverIcons(_ html: String, baseURL: URL) -> [URL] {
        var found: [(url: URL, score: Int)] = []
        tokenize(html) { token in
            guard case .open(let name, let attrs, _) = token, name == "link" else { return }
            let a = attributes(attrs)
            let rel = (a["rel"] ?? "").lowercased()
            let words = rel.split(separator: " ")
            let touch = rel.contains("apple-touch-icon")
            guard touch || words.contains("icon") || rel.contains("mask-icon"),
                  let href = a["href"], !href.hasPrefix("data:"),
                  let u = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }
            let size = (a["sizes"] ?? "").lowercased().split(separator: " ")
                .compactMap { Int($0.split(separator: "x").first ?? "") }.max() ?? (touch ? 180 : 16)
            let svg = u.path.lowercased().hasSuffix(".svg") || (a["type"] ?? "").contains("svg") || rel.contains("mask-icon")
            // SVGs draw at any size, but mask icons are one flat colour: rank them after real bitmaps.
            let score = svg ? 40 : min(size, 512) + (touch ? 1 : 0)
            found.append((u, score))
        }
        var seen = Set<URL>()
        return found.sorted { $0.score > $1.score }.map(\.url).filter { seen.insert($0).inserted }
    }

    // MARK: Readability (basic)

    /// Pull the main text out of a full web page. Intentionally simple:
    /// prefer <article>, then <main>, then the page's paragraphs.
    /// The page's main article text (see Readable).
    public static func extractMainContent(_ html: String) -> String { Readable.extract(html).html }

    static func removeElements(_ tags: [String], from html: String) -> String {
        var s = html
        for t in tags {
            if let re = try? NSRegularExpression(pattern: "<\(t)\\b[^>]*>[\\s\\S]*?</\(t)>", options: [.caseInsensitive]) {
                s = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ")
            }
        }
        return s
    }

}

public extension ContentBlock {
    /// A cheap fingerprint: the length of the block's text (or URL), without building a string.
    var plainLength: Int {
        switch self {
        case .heading(let i, _), .paragraph(let i), .quote(let i), .listItem(let i, _), .caption(let i):
            return i.text.characters.count
        case .code(let s): return s.utf8.count
        case .image(let u, _, _), .embed(let u): return u.utf8.count
        case .table(let rows, _): return rows.count
        case .rule: return -1
        case .gap: return -2
        }
    }
}
