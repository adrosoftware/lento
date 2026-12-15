// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A node of an OPML outline: either a folder (no feed URL) or a feed.
public struct OPMLNode: Hashable, Sendable {
    public var title: String
    public var feedURL: String?
    public var siteURL: String?
    public var children: [OPMLNode]

    public init(title: String, feedURL: String? = nil, siteURL: String? = nil, children: [OPMLNode] = []) {
        self.title = title; self.feedURL = feedURL; self.siteURL = siteURL; self.children = children
    }

    public var isFolder: Bool { feedURL == nil }

    /// All feeds under this node, with the path of folder names leading to them.
    public func flattened(path: [String] = []) -> [(path: [String], node: OPMLNode)] {
        if !isFolder { return [(path, self)] }
        let p = title.isEmpty ? path : path + [title]
        return children.flatMap { $0.flattened(path: p) }
    }
}

public enum OPML {
    public static func parse(_ data: Data) throws -> [OPMLNode] {
        let d = Delegate()
        let p = XMLParser(data: data)
        p.delegate = d
        guard p.parse() || !d.root.children.isEmpty else {
            throw FeedParseError.invalid(p.parserError?.localizedDescription ?? "Invalid OPML")
        }
        return d.root.children
    }

    public static func export(_ roots: [OPMLNode], title: String = "Subscriptions", date: Date = Date()) -> String {
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head>
            <title>\(HTML.escape(title))</title>
            <dateCreated>\(ISO8601DateFormatter().string(from: date))</dateCreated>
          </head>
          <body>

        """
        func write(_ n: OPMLNode, _ depth: Int) {
            let pad = String(repeating: "  ", count: depth + 2)
            let t = HTML.escape(n.title)
            if let url = n.feedURL {
                var line = "\(pad)<outline type=\"rss\" text=\"\(t)\" title=\"\(t)\" xmlUrl=\"\(HTML.escape(url))\""
                if let s = n.siteURL { line += " htmlUrl=\"\(HTML.escape(s))\"" }
                out += line + "/>\n"
            } else {
                out += "\(pad)<outline text=\"\(t)\" title=\"\(t)\">\n"
                n.children.forEach { write($0, depth + 1) }
                out += "\(pad)</outline>\n"
            }
        }
        roots.forEach { write($0, 0) }
        out += "  </body>\n</opml>\n"
        return out
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var root = OPMLNode(title: "")
        private var path: [OPMLNode] = []

        override init() { super.init(); path = [root] }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String] = [:]) {
            guard name.lowercased() == "outline" else { return }
            let xml = a["xmlUrl"] ?? a["xmlurl"] ?? a["url"]
            let node = OPMLNode(title: a["title"] ?? a["text"] ?? "", feedURL: xml?.isEmpty == false ? xml : nil,
                                siteURL: a["htmlUrl"] ?? a["htmlurl"])
            path.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard name.lowercased() == "outline", path.count > 1 else { return }
            let node = path.removeLast()
            path[path.count - 1].children.append(node)
            if path.count == 1 { root = path[0] }
        }

        func parserDidEndDocument(_ parser: XMLParser) { root = path[0] }
    }
}
