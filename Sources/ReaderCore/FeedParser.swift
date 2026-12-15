// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import FeedKit

public struct ParsedItem: Hashable, Sendable {
    public var guid: String
    public var title: String
    public var url: String?
    public var author: String?
    public var content: String   // HTML (or text)
    public var published: Date?
    public var enclosureURL: String?
    public var enclosureType: String?
    /// A picture for list thumbnails, from media:thumbnail / media:content when the feed has one.
    public var imageURL: String?

    public init(guid: String, title: String, url: String? = nil, author: String? = nil, content: String,
                published: Date? = nil, enclosureURL: String? = nil, enclosureType: String? = nil, imageURL: String? = nil) {
        self.guid = guid; self.title = title; self.url = url; self.author = author; self.content = content
        self.published = published; self.enclosureURL = enclosureURL; self.enclosureType = enclosureType
        self.imageURL = imageURL
    }

    /// The best thumbnail: media thumbnail or content, an image enclosure, then the first picture in the content.
    public var thumbnailURL: String? { thumbnailURL(fallbackBases: []) }

    /// Relative pictures resolve against the item's link, then `fallbackBases` (site, feed URL).
    public func thumbnailURL(fallbackBases: [URL?]) -> String? {
        let bases = [url.flatMap(URL.init(string:))] + fallbackBases
        if let i = imageURL, let r = ImageURL.resolve(i, bases: bases) { return r }
        if (enclosureType ?? "").hasPrefix("image"), let e = enclosureURL, let r = ImageURL.resolve(e, bases: bases) { return r }
        return HTML.firstImage(content, baseURL: bases[0], fallbackBases: fallbackBases)
    }
}

public struct ParsedFeed: Hashable, Sendable {
    public var title: String = ""
    public var siteURL: String?
    public var description: String?
    public var iconURL: String?
    public var items: [ParsedItem] = []
    public init() {}
}

public enum FeedParseError: Error { case notAFeed, invalid(String) }

public enum FeedParser {
    /// Parse RSS 2.0 / RSS 1.0 (RDF) / Atom / JSON Feed, podcast enclosures included.
    /// FeedKit does the parsing; a small built-in parser is the fallback for feeds FeedKit
    /// rejects and for Atom `xhtml` content, which needs its markup kept.
    public static func parse(_ data: Data, baseURL: URL? = nil) throws -> ParsedFeed {
        if let kit = try? FeedKit.Feed(data: data) {
            var f = map(kit, baseURL: baseURL)
            if case .atom = kit, f.items.contains(where: { $0.content.isEmpty }),
               let legacy = try? parseLegacy(data, baseURL: baseURL) {
                let byGuid = Dictionary(legacy.items.map { ($0.guid, $0.content) }, uniquingKeysWith: { a, _ in a })
                for i in f.items.indices where f.items[i].content.isEmpty {
                    f.items[i].content = byGuid[f.items[i].guid] ?? ""
                }
            }
            if !f.items.isEmpty || !f.title.isEmpty { return f }
        }
        return try parseLegacy(data, baseURL: baseURL)
    }

    static func map(_ feed: FeedKit.Feed, baseURL: URL?) -> ParsedFeed {
        var f = ParsedFeed()
        let r = { (s: String?) in s.map { resolve($0, baseURL) } }
        switch feed {
        case .rss(let rss):
            let ch = rss.channel
            f.title = ch?.title ?? ""
            f.siteURL = ch?.link
            f.description = ch?.description
            f.iconURL = ch?.image?.url ?? ch?.iTunes?.image?.attributes?.href
            f.items = (ch?.items ?? []).map { rssItem($0, r) }
        case .rdf(let rdf):
            f.title = rdf.channel?.title ?? ""
            f.siteURL = rdf.channel?.link
            f.description = rdf.channel?.description
            f.iconURL = rdf.image?.url
            f.items = (rdf.items ?? []).map { rssItem($0, r) }
        case .atom(let atom):
            f.title = atom.title?.text ?? ""
            f.siteURL = r(atom.links?.first { ($0.attributes?.rel ?? "alternate") == "alternate" }?.attributes?.href)
            f.description = atom.subtitle?.text
            f.iconURL = r(atom.icon ?? atom.logo)
            f.items = (atom.entries ?? []).map { e in
                let link = e.links?.first { ($0.attributes?.rel ?? "alternate") == "alternate" }?.attributes?.href
                let enc = e.links?.first { $0.attributes?.rel == "enclosure" }?.attributes
                let url = r(link)
                return ParsedItem(
                    guid: e.id ?? url ?? (e.title ?? "") + (e.published?.description ?? ""),
                    title: HTML.plainText(e.title ?? ""),
                    url: url,
                    author: e.authors?.first?.name,
                    content: richest([e.content?.text, e.summary?.text, e.media?.description?.text]),
                    published: e.published ?? e.updated,
                    enclosureURL: r(enc?.href), enclosureType: enc?.type)
            }
        case .json(let json):
            f.title = json.title ?? ""
            f.siteURL = json.homePageURL
            f.description = json.description
            f.iconURL = json.icon ?? json.favicon
            f.items = (json.items ?? []).map { it in
                let url = r(it.url ?? it.externalURL)
                let att = it.attachments?.first
                return ParsedItem(
                    guid: it.id ?? url ?? UUID().uuidString,
                    title: HTML.plainText(it.title ?? ""),
                    url: url,
                    author: it.author?.name ?? it.authors?.first?.name,
                    content: richest([it.contentHtml, it.contentText.map { HTML.escape($0).replacingOccurrences(of: "\n\n", with: "<br><br>") }, it.summary]),
                    published: it.datePublished ?? it.dateModified,
                    enclosureURL: r(att?.url), enclosureType: att?.mimeType)
            }
        }
        f.title = HTML.plainText(f.title)
        if let d = f.description { f.description = HTML.plainText(d) }
        return f
    }

    /// The richest of a few candidate bodies: the first in preference order unless a later one
    /// carries clearly more text (some feeds put a stub in content:encoded and the post in description).
    static func richest(_ candidates: [String?]) -> String {
        let c = candidates.compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let first = c.first else { return "" }
        func words(_ s: String) -> Int { HTML.plainText(s).split(whereSeparator: { $0.isWhitespace }).count }
        var best = first, bestWords = words(first)
        for other in c.dropFirst() {
            let w = words(other)
            if w > bestWords * 2 && w > bestWords + 30 { best = other; bestWords = w }
        }
        return best
    }

    static func rssItem(_ it: RSSFeedItem, _ r: (String?) -> String?) -> ParsedItem {
        let link = r(it.link) ?? it.guid?.text.flatMap { $0.hasPrefix("http") ? $0 : nil }
        let guid = it.guid?.text ?? link ?? (it.title ?? "") + (it.pubDate?.description ?? "")
        let media = it.media
        let thumbs: [MediaThumbnail] = media?.thumbnails ?? media?.group?.thumbnails ?? []
        let contents: [MediaContent] = media?.contents ?? media?.group?.contents ?? []
        let thumb: String? = thumbs.first?.attributes?.url
        let image: MediaContent? = contents.first { c in (c.attributes?.medium ?? "image") == "image" }
        let mediaImage: String? = image?.attributes?.url
        return ParsedItem(
            guid: guid.trimmingCharacters(in: .whitespacesAndNewlines),
            title: HTML.plainText(it.title ?? ""),
            url: link,
            author: (it.dublinCore?.creator ?? it.author ?? it.iTunes?.author).map { HTML.plainText($0) },
            content: richest([it.content?.encoded, it.description, it.media?.description?.text]),
            published: it.pubDate ?? it.dublinCore?.date,
            enclosureURL: r(it.enclosure?.attributes?.url), enclosureType: it.enclosure?.attributes?.type,
            imageURL: r(thumb ?? mediaImage))
    }

    static func parseLegacy(_ data: Data, baseURL: URL? = nil) throws -> ParsedFeed {
        let head = String(decoding: data.prefix(512), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("{") {
            return try parseJSON(data, baseURL: baseURL)
        }
        let delegate = XMLFeedDelegate(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        let ok = parser.parse()
        guard delegate.kind != nil else { throw FeedParseError.notAFeed }
        if !ok && delegate.feed.items.isEmpty && delegate.feed.title.isEmpty {
            throw FeedParseError.invalid(parser.parserError?.localizedDescription ?? "parse error")
        }
        var feed = delegate.feed
        feed.title = HTML.plainText(feed.title)
        if let d = feed.description { feed.description = HTML.plainText(d) }
        return feed
    }

    // MARK: JSON Feed

    private struct JSONFeed: Decodable {
        struct Author: Decodable { var name: String? }
        struct Item: Decodable {
            var id: String?
            var url: String?
            var title: String?
            var content_html: String?
            var content_text: String?
            var summary: String?
            var date_published: String?
            var date_modified: String?
            var author: Author?
            var authors: [Author]?
        }
        var version: String?
        var title: String?
        var home_page_url: String?
        var description: String?
        var icon: String?
        var favicon: String?
        var items: [Item]?
    }

    static func parseJSON(_ data: Data, baseURL: URL?) throws -> ParsedFeed {
        let j: JSONFeed
        do { j = try JSONDecoder().decode(JSONFeed.self, from: data) } catch { throw FeedParseError.notAFeed }
        guard j.version?.contains("jsonfeed") == true || j.items != nil else { throw FeedParseError.notAFeed }
        var f = ParsedFeed()
        f.title = j.title ?? ""
        f.siteURL = j.home_page_url
        f.description = j.description
        f.iconURL = j.icon ?? j.favicon
        let dates = DateParser()
        f.items = (j.items ?? []).map { it in
            let url = it.url.flatMap { resolve($0, baseURL) }
            return ParsedItem(
                guid: it.id ?? it.url ?? UUID().uuidString,
                title: HTML.plainText(it.title ?? ""),
                url: url,
                author: it.author?.name ?? it.authors?.first?.name,
                content: it.content_html ?? it.content_text.map(HTML.escape) ?? it.summary ?? "",
                published: (it.date_published ?? it.date_modified).flatMap(dates.parse)
            )
        }
        return f
    }

    static func resolve(_ s: String, _ base: URL?) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: t, relativeTo: base) { return u.absoluteString }
        return t
    }
}

/// Parses RFC 822 and ISO 8601 dates, the usual suspects in feeds.
public final class DateParser {
    private let rfc: [DateFormatter]
    private let iso = ISO8601DateFormatter()
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public init() {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm zzz",
            "dd MMM yyyy HH:mm:ss zzz",
            "dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd",
        ]
        rfc = formats.map { fmt in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = fmt
            return f
        }
    }

    public func parse(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let d = iso.date(from: s) ?? isoFrac.date(from: s) { return d }
        for f in rfc { if let d = f.date(from: s) { return d } }
        // Common oddity: "GMT+00:00" or extra trailing text.
        let cleaned = s.replacingOccurrences(of: "UT", with: "GMT")
        for f in rfc { if let d = f.date(from: cleaned) { return d } }
        return nil
    }
}

private final class XMLFeedDelegate: NSObject, XMLParserDelegate {
    enum Kind { case rss, atom }
    var kind: Kind?
    var feed = ParsedFeed()
    let baseURL: URL?
    let dates = DateParser()

    private var stack: [String] = []
    private var text = ""
    private var item: [String: String]?
    private var itemLink: String?
    private var inAuthor = false
    // Atom xhtml content is real XML: re-serialize it.
    private var xhtmlDepth = 0
    private var xhtmlTarget: String?

    init(baseURL: URL?) { self.baseURL = baseURL }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        if xhtmlDepth > 0 {
            xhtmlDepth += 1
            var tag = "<\(name)"
            for (k, v) in attrs { tag += " \(k)=\"\(HTML.escape(v))\"" }
            text += tag + ">"
            return
        }
        stack.append(name)
        let lower = name.lowercased()
        if kind == nil {
            if lower == "rss" || lower == "rdf:rdf" || lower == "channel" { kind = .rss }
            else if lower == "feed" { kind = .atom }
        }
        switch lower {
        case "item", "entry":
            item = [:]; itemLink = nil
        case "author":
            inAuthor = true
        case "link":
            if kind == .atom || attrs["href"] != nil {
                let rel = attrs["rel"] ?? "alternate"
                if let href = attrs["href"], rel == "alternate" {
                    let resolved = FeedParser.resolve(href, baseURL)
                    if item != nil { if itemLink == nil { itemLink = resolved } }
                    else if feed.siteURL == nil && name == "link" { feed.siteURL = resolved }
                }
            }
        case "content", "summary":
            if kind == .atom && attrs["type"] == "xhtml" {
                xhtmlDepth = 1; xhtmlTarget = lower
            }
        case "enclosure":
            if item != nil, let u = attrs["url"] { item?["enclosure_url"] = u; item?["enclosure_type"] = attrs["type"] ?? "" }
        default: break
        }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += xhtmlDepth > 0 ? HTML.escape(string) : string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if xhtmlDepth > 1 {
            xhtmlDepth -= 1
            text += "</\(name)>"
            return
        }
        if xhtmlDepth == 1 {
            xhtmlDepth = 0
            if item != nil, let t = xhtmlTarget { item?[t] = text }
            xhtmlTarget = nil
            stack.removeLast()
            text = ""
            return
        }
        let lower = name.lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.dropLast().last?.lowercased()
        defer { if !stack.isEmpty { stack.removeLast() }; text = "" }

        if item != nil {
            switch lower {
            case "item", "entry":
                finishItem()
            case "author", "dc:creator":
                if lower == "author" { inAuthor = false }
                if !value.isEmpty, item?["author"] == nil { item?["author"] = value }
            case "name":
                if inAuthor, !value.isEmpty { item?["author"] = value }
            case "link":
                if !value.isEmpty, itemLink == nil { itemLink = FeedParser.resolve(value, baseURL) }
            default:
                if !value.isEmpty, item?[lower] == nil { item?[lower] = text }
            }
            return
        }
        // Channel / feed level
        switch lower {
        case "title":
            if parent == "channel" || parent == "feed" { feed.title = value }
        case "link":
            if (parent == "channel") && !value.isEmpty && feed.siteURL == nil { feed.siteURL = value }
        case "description", "subtitle":
            if parent == "channel" || parent == "feed" { feed.description = value }
        case "url":
            if parent == "image" { feed.iconURL = value }
        case "icon", "logo":
            if parent == "feed", feed.iconURL == nil || lower == "icon" { feed.iconURL = FeedParser.resolve(value, baseURL) }
        default: break
        }
    }

    private func finishItem() {
        guard let it = item else { return }
        let content = it["content:encoded"] ?? it["content"] ?? it["description"] ?? it["summary"] ?? ""
        let dateRaw = it["pubdate"] ?? it["published"] ?? it["dc:date"] ?? it["updated"] ?? it["issued"]
        let link = itemLink ?? it["guid"].flatMap { $0.hasPrefix("http") ? $0 : nil }
        let guid = it["guid"] ?? it["id"] ?? link ?? (it["title"] ?? "") + (dateRaw ?? "")
        feed.items.append(ParsedItem(
            guid: guid.trimmingCharacters(in: .whitespacesAndNewlines),
            title: HTML.plainText(it["title"] ?? ""),
            url: link,
            author: it["author"].map { HTML.plainText($0) },
            content: content,
            published: dateRaw.flatMap(dates.parse),
            enclosureURL: it["enclosure_url"], enclosureType: it["enclosure_type"]
        ))
        item = nil
        itemLink = nil
    }
}
