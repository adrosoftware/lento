// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// How Lento introduces itself to web servers. No per-user identifiers, ever.
public enum UserAgent {
    /// Where site owners can read about Lento. One place, so it can move to the GitHub repo later.
    public static let infoURL = "https://adro.rocks/lento"

    public static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    public static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
    }

    /// For feeds, feed discovery and favicons: `Lento/1.0.0 (Macintosh; macOS 26.3; +https://adro.rocks/lento)`.
    public static func feed(version: String = appVersion, os: String = osVersion) -> String {
        "Lento/\(version) (Macintosh; macOS \(os); +\(infoURL))"
    }

    /// For article pages and the Web view: Safari's own user agent with `Lento/<version>` appended, so
    /// sites serve their normal page while still seeing who's asking.
    public static func browser(version: String = appVersion, os: String = osVersion) -> String {
        // Safari reports a frozen macOS 10_15_7 in its UA string; copy that rather than the real version.
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15 Lento/\(version)"
    }

    /// Appended to WKWebView's own Safari-style user agent.
    public static var webViewSuffix: String { "Lento/\(appVersion)" }
}
