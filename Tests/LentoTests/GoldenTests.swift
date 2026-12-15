// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import ReaderCore

/// Golden files: real feed items and pages (Fixtures/reader/*.html; third-party text scrambled letter
/// by letter, markup untouched) run through the parser and normalizer. The outline must match the
/// .golden file next to each fixture. To accept a change on purpose: LENTO_UPDATE_GOLDEN=1 swift test.
@Suite struct GoldenTests {
    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/reader")

    static var fixtures: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".html") }.map { String($0.dropLast(5)) }.sorted()
    }

    static func outline(_ blocks: [ContentBlock]) -> String {
        func one(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: " ⏎ ") }
        return blocks.map { b -> String in
            switch b {
            case .heading(let s, let l): return "H\(l) \(one(s.plain))"
            case .paragraph(let s): return "P \(one(s.plain))"
            case .quote(let s): return "Q \(one(s.plain))"
            case .listItem(let s, let n): return "LI\(n.map { " \($0)." } ?? "") \(one(s.plain))"
            case .code(let s): return "CODE \(s.split(separator: "\n").count) lines"
            case .caption(let s): return "CAP \(one(s.plain))"
            case .image(let u, _, _): return "IMG \(u)"
            case .embed(let u): return "EMBED \(u)"
            case .rule: return "HR"
            case .gap: return "GAP"
            case .table(let rows, let h): return "TABLE \(rows.count)x\(rows.map(\.count).max() ?? 0)\(h ? " header" : "")"
            }
        }.joined(separator: "\n") + "\n"
    }

    @Test(arguments: fixtures) func matchesGolden(_ name: String) throws {
        let raw = try String(contentsOf: Self.dir.appendingPathComponent(name + ".html"), encoding: .utf8)
        let title = raw.firstMatch(of: /<!-- title: (.*) -->/).map { String($0.1) } ?? ""
        let fromSite = name.hasSuffix("-page")
        let blocks = Normalize.article(HTML.blocks(raw), title: title, fromSite: fromSite)
        let got = Self.outline(blocks)
        let golden = Self.dir.appendingPathComponent(name + ".golden")
        if ProcessInfo.processInfo.environment["LENTO_UPDATE_GOLDEN"] == "1" || !FileManager.default.fileExists(atPath: golden.path) {
            try got.write(to: golden, atomically: true, encoding: .utf8)
        }
        #expect(got == (try String(contentsOf: golden, encoding: .utf8)), "\(name): outline changed")
    }
}
