// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore
@testable import Storage

/// Answers every request from memory and remembers the User-Agent and Accept headers per host.
final class RecordingProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var seen: [String: [(ua: String, accept: String)]] = [:]
    static let lock = NSLock()

    static func requests(to host: String) -> [(ua: String, accept: String)] { lock.withLock { seen[host] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let host = request.url?.host ?? ""
        let ua = request.value(forHTTPHeaderField: "User-Agent") ?? ""
        let accept = request.value(forHTTPHeaderField: "Accept") ?? ""
        Self.lock.withLock { Self.seen[host, default: []].append((ua, accept)) }
        // "refuses" hosts turn away anything that isn't a browser, the way CBC does.
        let refused = host.hasPrefix("refuses") && !ua.contains("Safari")
        let body = refused ? Data("<html><title>Forbidden</title></html>".utf8)
            : Data("<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>T</title><item><title>A</title><link>https://x.example/a</link></item></channel></rss>".utf8)
        let resp = HTTPURLResponse(url: request.url!, statusCode: refused ? 403 : 200, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": refused ? "text/html" : "application/rss+xml"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite struct ReadAsBrowserTests {
    func fetcher() -> FeedFetcher {
        let c = FeedFetcher.makeSession().configuration
        c.protocolClasses = [RecordingProtocol.self]
        return FeedFetcher(session: URLSession(configuration: c))
    }

    @Test func byDefaultLentoOnlySendsItsOwnName() async throws {
        await #expect(throws: (any Error).self) {
            _ = try await fetcher().refreshUpgrading(url: "https://refuses-a.example/feed", etag: nil, lastModified: nil)
        }
        let sent = RecordingProtocol.requests(to: "refuses-a.example")
        #expect(sent.count == 1)                                   // no automatic second try
        #expect(sent[0].ua.hasPrefix("Lento/") && sent[0].ua.contains("+https://adro.rocks/lento"))
        #expect(!sent[0].ua.contains("Safari"))
    }

    @Test func readAsBrowserUsesSafarisNamePlusLentos() async throws {
        let (result, _) = try await fetcher().refreshUpgrading(url: "https://refuses-b.example/feed", etag: nil, lastModified: nil, asBrowser: true)
        guard case .updated = result else { Issue.record("expected the feed"); return }
        let sent = RecordingProtocol.requests(to: "refuses-b.example")
        #expect(sent.count == 1)                                   // straight away, no wasted first try
        #expect(sent[0].ua.contains("Safari/") && sent[0].ua.hasSuffix(" Lento/\(UserAgent.appVersion)"))
        #expect(sent[0].accept.contains("application/rss+xml"))    // still asks for a feed
    }

    @Test func theChoiceIsKeptPerFeed() throws {
        let s = try FeedStore.inMemory()
        let a = try s.addFeed(url: "https://a.example/feed", parsed: nil)
        let b = try s.addFeed(url: "https://b.example/feed", parsed: nil)
        #expect(s.feeds().allSatisfy { !$0.readAsBrowser })       // off by default
        try s.setFeedReadAsBrowser(a, true)
        #expect(s.feeds().first { $0.id == a }?.readAsBrowser == true)
        #expect(s.feeds().first { $0.id == b }?.readAsBrowser == false)
        try s.setFeedReadAsBrowser(a, false)
        #expect(s.feeds().first { $0.id == a }?.readAsBrowser == false)
    }
}
