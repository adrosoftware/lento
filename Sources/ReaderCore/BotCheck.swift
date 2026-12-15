// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Recognises a bot-protection challenge (Cloudflare's "Just a moment…", DataDome, Imperva and the
/// like) in place of a feed. A person passes these in a browser; a feed reader can't, and Lento
/// doesn't try to get round them. Knowing it's a challenge lets Lento say so instead of calling
/// the feed gone or moved.
public enum BotCheck {
    /// The protection's name, or nil if this response isn't a challenge.
    public static func provider(status: Int, headers: [String: String], body: Data) -> String? {
        let h = Dictionary(headers.map { ($0.key.lowercased(), $0.value.lowercased()) }, uniquingKeysWith: { a, _ in a })
        let server = h["server"] ?? ""
        // Cloudflare says so outright on its newer challenges.
        if h["cf-mitigated"] == "challenge" { return "Cloudflare" }
        // Everything else: only refusals, or a web page served where a feed should be.
        let refused = [403, 429, 503].contains(status)
        let page = (200..<300).contains(status) && (h["content-type"] ?? "").contains("html")
        guard refused || page else { return nil }
        let text = String(decoding: body.prefix(120_000), as: UTF8.self).lowercased()
        func has(_ any: [String]) -> Bool { any.contains { text.contains($0) } }
        if server.contains("cloudflare") || h["cf-ray"] != nil,
           has(["<title>just a moment", "challenge-platform", "cf_chl_opt", "attention required! | cloudflare", "cf-turnstile", "cf-chl-"]) {
            return "Cloudflare"
        }
        if h["x-datadome"] != nil || server.contains("datadome") || has(["captcha-delivery.com", "geo.captcha-delivery"]) { return "DataDome" }
        if h["x-iinfo"] != nil || has(["_incapsula_resource", "incapsula incident id"]) { return "Imperva" }
        if server.contains("ddos-guard") || has(["ddos-guard"]) && refused { return "DDoS-Guard" }
        if server.contains("sucuri") || has(["sucuri website firewall"]) { return "Sucuri" }
        if has(["px-captcha", "_pxappid"]) { return "HUMAN (PerimeterX)" }
        if server.contains("akamaighost") && refused && has(["access denied", "reference #"]) { return "Akamai" }
        if refused, has(["<title>just a moment", "checking your browser", "enable javascript and cookies to continue"]) { return "a bot check" }
        return nil
    }

    /// The error text a refresh records; FetchProblem turns it back into plain words.
    public static func errorText(_ provider: String) -> String { "Bot check (\(provider))" }

    public static func provider(inError raw: String) -> String? {
        guard let r = raw.range(of: "Bot check ("), let end = raw[r.upperBound...].firstIndex(of: ")") else { return nil }
        return String(raw[r.upperBound..<end])
    }
}
