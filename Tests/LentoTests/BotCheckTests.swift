// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

@Suite struct BotCheckTests {
    func page(_ title: String, _ extra: String = "") -> Data {
        Data("<!doctype html><html><head><title>\(title)</title></head><body>\(extra)</body></html>".utf8)
    }

    @Test func cloudflareChallenge() {
        #expect(BotCheck.provider(status: 403, headers: ["cf-mitigated": "challenge"], body: Data()) == "Cloudflare")
        #expect(BotCheck.provider(status: 403, headers: ["Server": "cloudflare", "CF-RAY": "x"],
                                  body: page("Just a moment...", "<script src='/cdn-cgi/challenge-platform/x.js'></script>")) == "Cloudflare")
        #expect(BotCheck.provider(status: 200, headers: ["Server": "cloudflare", "Content-Type": "text/html"],
                                  body: page("Example", "<div class='cf-turnstile'></div>")) == "Cloudflare")
    }

    @Test func otherProviders() {
        #expect(BotCheck.provider(status: 403, headers: ["X-DataDome": "protected"], body: page("x")) == "DataDome")
        #expect(BotCheck.provider(status: 403, headers: [:], body: page("x", "_Incapsula_Resource")) == "Imperva")
        #expect(BotCheck.provider(status: 503, headers: ["Server": "ddos-guard"], body: page("x")) == "DDoS-Guard")
    }

    @Test func plainRefusalsAndMissingPagesAreNotChallenges() {
        // A 404 page that happens to load a protection script is still just gone.
        #expect(BotCheck.provider(status: 404, headers: ["Server": "istio-envoy"], body: page("Not found", "captcha-delivery.com")) == nil)
        #expect(BotCheck.provider(status: 403, headers: ["Server": "cloudflare"], body: page("Forbidden")) == nil)
        #expect(BotCheck.provider(status: 200, headers: ["Content-Type": "application/rss+xml"], body: Data("<rss/>".utf8)) == nil)
    }

    @Test func plainWordsForTheReader() {
        let p = FetchProblem(raw: BotCheck.errorText("Cloudflare"))
        #expect(p.cause == .botCheck && p.action == .findFeed)
        #expect(p.message.contains("Cloudflare") && p.message.contains("browser"))
        #expect(BotCheck.provider(inError: "Bot check (DataDome)") == "DataDome")
    }
}
