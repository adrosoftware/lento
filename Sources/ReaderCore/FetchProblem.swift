// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A failed refresh in plain words, with the one thing worth doing about it.
public struct FetchProblem: Equatable, Sendable {
    public enum Action: Equatable, Sendable { case retry, findFeed, none }
    /// What kind of trouble, for grouping broken feeds.
    public enum Cause: String, CaseIterable, Sendable {
        case botCheck, gone, moved, blocked, slow, rateLimited, other
        public var label: String {
            switch self {
            case .botCheck: "Behind a bot check"
            case .gone: "Gone"
            case .moved: "Moved or no longer a feed"
            case .blocked: "Blocked"
            case .slow: "Not responding"
            case .rateLimited: "Asked Lento to slow down"
            case .other: "Other problems"
            }
        }
    }
    public var message: String
    public var action: Action
    public var cause: Cause = .other

    public init(raw: String) {
        let r = raw.lowercased()
        func code(_ c: String) -> Bool { r.contains("http \(c)") || r.contains("answered \(c)") }
        if let who = BotCheck.provider(inError: raw) {
            let name = who == "a bot check" ? "bot protection" : "bot protection (\(who))"
            message = "The site's \(name) stops feed readers. It opens in a browser because a person passes the check there. You can read this feed as a browser, try the site's other feed links, or ask the site to let feed readers through."
            action = .findFeed; cause = .botCheck
        } else if r.contains("app transport security") || r.contains("secure connection") {
            message = "This feed only works over an insecure (http) connection. Lento now allows that and will try again."
            action = .retry
        } else if code("404") || code("410") {
            message = "This address isn't a feed any more: the site says the page is gone."
            action = .findFeed; cause = .gone
        } else if code("401") || code("403") {
            message = "The site turned Lento away. It may need a subscription, or it blocks feed readers."
            action = .findFeed; cause = .blocked
        } else if code("429") {
            message = "The site asked Lento to slow down. It will try again later."
            action = .none; cause = .rateLimited
        } else if r.contains("http 5") {
            message = "The site is having trouble right now. Lento will try again later."
            action = .retry; cause = .slow
        } else if r.contains("not a valid feed") || r.contains("no feed found") {
            message = "This address now shows a web page, not a feed. The site may have moved its feed."
            action = .findFeed; cause = .moved
        } else if r.contains("timed out") {
            message = "The site didn't respond in time. Lento will try again later, or allow more time in Settings › General."
            action = .retry; cause = .slow
        } else if r.contains("hostname could not be found") || r.contains("server with the specified hostname") {
            message = "This site doesn't exist any more (its address can't be found)."
            action = .findFeed; cause = .gone
        } else if r.contains("offline") || r.contains("network connection was lost") {
            message = "Your Mac is offline. Lento will try again when you're back online."
            action = .none
        } else if r.contains("certificate") || r.contains("ssl") || r.contains("tls") {
            message = "The site's security certificate isn't valid, so Lento won't trust it."
            action = .retry
        } else {
            message = "Lento couldn't refresh this feed. It will try again later."
            action = .retry
        }
    }
}
