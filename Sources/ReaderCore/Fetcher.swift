// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

public struct FetchError: Error, CustomStringConvertible, Sendable {
    public let message: String
    public init(_ m: String) { message = m }
    public var description: String { message }
}

public struct DiscoveredFeed: Sendable, Identifiable {
    public var url: URL
    public var feed: ParsedFeed
    public var id: String { url.absoluteString }
    public init(url: URL, feed: ParsedFeed) { self.url = url; self.feed = feed }

    /// Posts a week, from the dates of the items the feed carries.
    public var postsPerWeek: Double? {
        let dates = feed.items.compactMap(\.published).sorted()
        guard dates.count >= 2, let first = dates.first, let last = dates.last else { return nil }
        let days = max(last.timeIntervalSince(first) / 86_400, 0.5)
        return Double(dates.count - 1) / days * 7
    }

    /// Whether most items carry whole posts (false: summaries or teasers).
    public var sendsFullText: Bool {
        let sample = feed.items.prefix(6)
        guard !sample.isEmpty else { return false }
        return sample.filter { !Readable.looksLikeTeaser($0.content) }.count * 2 > sample.count
    }
}

/// Network side: discovery, refresh, full-text. Stateless and Sendable.
public struct FeedFetcher: Sendable {
    public let session: URLSession

    public init(session: URLSession = FeedFetcher.makeSession()) { self.session = session }

    /// How long a feed or article page may take before Lento gives up (Settings › General).
    public static let defaultTimeout: TimeInterval = 20

    public static func makeSession(timeout: TimeInterval = defaultTimeout) -> URLSession {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = timeout
        c.httpMaximumConnectionsPerHost = 4
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = [
            "User-Agent": UserAgent.feed(),
            "Accept": "application/rss+xml, application/atom+xml, application/feed+json, application/json, application/xml;q=0.9, text/xml;q=0.9, text/html;q=0.8, */*;q=0.5",
        ]
        return URLSession(configuration: c)
    }

    /// Normalise user input: "example.com" → "https://example.com".
    public static func normalizedURL(_ input: String) -> URL? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.hasPrefix("feed://") { s = "https://" + s.dropFirst(7) }
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), u.host != nil else { return nil }
        return u
    }

    public func get(_ url: URL, etag: String? = nil, lastModified: String? = nil, browser: Bool = false, feedAccept: Bool = false) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        if browser {
            req.setValue(UserAgent.browser(), forHTTPHeaderField: "User-Agent")
            if !feedAccept { req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept") }
            req.setValue(Locale.preferredLanguages.prefix(2).joined(separator: ", "), forHTTPHeaderField: "Accept-Language")
        }
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified { req.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw FetchError("No HTTP response") }
        return (data, http)
    }

    /// A YouTube, Reddit, Mastodon or Bluesky page becomes its feed's address; anything else stays.
    func knownFeed(_ url: URL?) async -> URL? {
        guard let url else { return nil }
        if let f = FeedLinks.feedURL(for: url) { return f }
        if FeedLinks.isYouTubeChannelPage(url), let (d, r) = try? await get(url, browser: true), (200..<300).contains(r.statusCode),
           let id = FeedLinks.youTubeChannelID(fromHTML: String(decoding: d, as: UTF8.self)) {
            return URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(id)")
        }
        return url
    }

    /// Find a feed from a site or feed URL.
    public func discover(_ input: String) async throws -> DiscoveredFeed {
        guard let url = await knownFeed(Self.normalizedURL(input)) else { throw FetchError("That doesn't look like a web address.") }
        let (data, resp) = try await get(url)
        guard (200..<300).contains(resp.statusCode) else { throw FetchError("The site answered \(resp.statusCode).") }
        let base = resp.url ?? url
        if let feed = try? FeedParser.parse(data, baseURL: base) {
            return DiscoveredFeed(url: base, feed: await withIcon(feed, base: base))
        }
        let html = String(decoding: data, as: UTF8.self)
        var candidates = HTML.discoverFeedLinks(html, baseURL: base)
        for path in ["/feed", "/rss.xml", "/atom.xml", "/feed.xml", "/index.xml", "/rss", "/feed.json"] {
            if let u = URL(string: path, relativeTo: base)?.absoluteURL, !candidates.contains(u) { candidates.append(u) }
        }
        let pageIcon = HTML.discoverIcon(html, baseURL: base)
        for c in candidates.prefix(10) {
            guard let (d, r) = try? await get(c), (200..<300).contains(r.statusCode),
                  var feed = try? FeedParser.parse(d, baseURL: r.url ?? c) else { continue }
            if feed.iconURL == nil { feed.iconURL = pageIcon?.absoluteString }
            if feed.siteURL == nil { feed.siteURL = base.absoluteString }
            return DiscoveredFeed(url: r.url ?? c, feed: await withIcon(feed, base: base))
        }
        throw FetchError("No feed found at that address.")
    }

    /// Every feed a site offers (a site often has posts, comments and per-topic feeds), up to five.
    public func discoverAll(_ input: String) async throws -> [DiscoveredFeed] {
        guard let url = await knownFeed(Self.normalizedURL(input)) else { throw FetchError("That doesn't look like a web address.") }
        let (data, resp) = try await get(url)
        guard (200..<300).contains(resp.statusCode) else { throw FetchError("The site answered \(resp.statusCode).") }
        let base = resp.url ?? url
        if let feed = try? FeedParser.parse(data, baseURL: base) {
            return [DiscoveredFeed(url: base, feed: await withIcon(feed, base: base))]
        }
        let html = String(decoding: data, as: UTF8.self)
        var candidates = HTML.discoverFeedLinks(html, baseURL: base)
        let advertised = !candidates.isEmpty
        if !advertised {
            for path in ["/feed", "/rss.xml", "/atom.xml", "/feed.xml", "/index.xml", "/rss", "/feed.json"] {
                if let u = URL(string: path, relativeTo: base)?.absoluteURL, !candidates.contains(u) { candidates.append(u) }
            }
        }
        let pageIcon = HTML.discoverIcon(html, baseURL: base)
        var found: [DiscoveredFeed] = []
        await withTaskGroup(of: (Int, DiscoveredFeed?).self) { group in
            for (i, c) in candidates.prefix(8).enumerated() {
                group.addTask {
                    guard let (d, r) = try? await get(c), (200..<300).contains(r.statusCode),
                          var feed = try? FeedParser.parse(d, baseURL: r.url ?? c) else { return (i, nil) }
                    if feed.iconURL == nil { feed.iconURL = pageIcon?.absoluteString ?? "https://\(base.host ?? "")/favicon.ico" }
                    if feed.siteURL == nil { feed.siteURL = base.absoluteString }
                    return (i, DiscoveredFeed(url: r.url ?? c, feed: feed))
                }
            }
            var byIndex: [(Int, DiscoveredFeed)] = []
            for await (i, f) in group { if let f { byIndex.append((i, f)) } }
            var seen = Set<String>()
            for (_, f) in byIndex.sorted(by: { $0.0 < $1.0 }) where seen.insert(f.url.absoluteString).inserted { found.append(f) }
        }
        guard !found.isEmpty else { throw FetchError("No feed found at that address.") }
        return Array(found.prefix(5))
    }

    /// Fill in an icon from the site's home page when the feed has none.
    public func withIcon(_ feed: ParsedFeed, base: URL) async -> ParsedFeed {
        guard feed.iconURL == nil else { return feed }
        var f = feed
        let site = feed.siteURL.flatMap(URL.init(string:)) ?? URL(string: "/", relativeTo: base)!.absoluteURL
        if let (d, r) = try? await get(site), (200..<300).contains(r.statusCode),
           let icon = HTML.discoverIcon(String(decoding: d, as: UTF8.self), baseURL: r.url ?? site) {
            f.iconURL = icon.absoluteString
        } else if let host = site.host {
            f.iconURL = "https://\(host)/favicon.ico"
        }
        return f
    }

    public enum RefreshResult: Sendable {
        case notModified
        case updated(ParsedFeed, etag: String?, lastModified: String?)
    }

    /// `asBrowser` is the reader's own per-feed choice ("Read as a browser"): Safari's user agent with
    /// `Lento/<version>` appended. Otherwise Lento only ever sends its own user agent; there's no
    /// automatic fallback.
    public func refresh(url: String, etag: String?, lastModified: String?, asBrowser: Bool = false) async throws -> RefreshResult {
        guard let u = URL(string: url) else { throw FetchError("Bad feed URL") }
        let got = try await get(u, etag: etag, lastModified: lastModified, browser: asBrowser, feedAccept: true)
        let (data, resp) = got
        if resp.statusCode == 304 { return .notModified }
        if let who = Self.botCheck(got) { throw FetchError(BotCheck.errorText(who)) }
        guard (200..<300).contains(resp.statusCode) else { throw FetchError("HTTP \(resp.statusCode)") }
        do {
            let feed = try FeedParser.parse(data, baseURL: resp.url ?? u)
            return .updated(feed, etag: resp.value(forHTTPHeaderField: "ETag"),
                            lastModified: resp.value(forHTTPHeaderField: "Last-Modified"))
        } catch {
            throw FetchError("Not a valid feed any more")
        }
    }

    static func botCheck(_ r: (Data, HTTPURLResponse)) -> String? {
        let headers = Dictionary(r.1.allHeaderFields.compactMap { k, v in (k as? String).map { ($0, "\(v)") } }, uniquingKeysWith: { a, _ in a })
        return BotCheck.provider(status: r.1.statusCode, headers: headers, body: r.0)
    }

    /// Refresh, asking for https first when the feed's address is plain http. Returns the
    /// address to keep when the secure one worked (or the site moved the feed for good).
    public func refreshUpgrading(url: String, etag: String?, lastModified: String?, asBrowser: Bool = false) async throws -> (RefreshResult, movedTo: String?) {
        if url.lowercased().hasPrefix("http://"), let secure = URL(string: "https://" + url.dropFirst(7)) {
            if let (data, resp) = try? await get(secure, browser: asBrowser, feedAccept: true), (200..<300).contains(resp.statusCode),
               let feed = try? FeedParser.parse(data, baseURL: resp.url ?? secure) {
                let final = (resp.url ?? secure).absoluteString
                return (.updated(feed, etag: resp.value(forHTTPHeaderField: "ETag"),
                                 lastModified: resp.value(forHTTPHeaderField: "Last-Modified")),
                        final.lowercased().hasPrefix("https://") ? final : nil)
            }
        }
        return (try await refresh(url: url, etag: etag, lastModified: lastModified, asBrowser: asBrowser), nil)
    }

    /// Download an article page as text, with the URL it ended up at after redirects.
    public func articlePage(of url: String) async throws -> (html: String, url: String) {
        guard let u = URL(string: url) else { throw FetchError("Bad article URL") }
        let (data, resp) = try await get(u, browser: true)
        guard (200..<300).contains(resp.statusCode) else { throw FetchError("HTTP \(resp.statusCode)") }
        return (Self.decodePage(data, contentType: resp.value(forHTTPHeaderField: "Content-Type")), (resp.url ?? u).absoluteString)
    }

    /// Download a page and extract its main article text with Lento's own extractor.
    public func fullArticle(of url: String) async throws -> Readable.Result {
        Readable.extract(try await articlePage(of: url).html)
    }

    /// Decode a page using its declared charset (header or <meta>), falling back to UTF-8 then Latin-1.
    static func decodePage(_ data: Data, contentType: String?) -> String {
        func charset(_ s: String?) -> String? {
            guard let s, let r = s.range(of: "charset=", options: .caseInsensitive) else { return nil }
            return String(s[r.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }).lowercased()
        }
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        let name = charset(contentType) ?? charset(head)
        if let name, name != "utf-8", name != "utf8" {
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if cf != kCFStringEncodingInvalidId {
                let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                if let s = String(data: data, encoding: enc) { return s }
            }
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }
}

