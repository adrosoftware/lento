// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import Storage

@Suite struct ResetTests {
    func scratch() throws -> (URL, UserDefaults, String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lento-reset-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("themes"), withIntermediateDirectories: true)
        let store = try FeedStore(path: dir.appendingPathComponent("library.sqlite").path)
        _ = try store.addFeed(url: "https://a.example/feed", parsed: nil)
        try Data("x".utf8).write(to: dir.appendingPathComponent("themes/mine.json"))
        let domain = "lento.reset.test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: domain)!
        d.set(Data("{}".utf8), forKey: "prefs.v1")
        return (dir, d, domain)
    }

    @Test func nothingHappensUnlessAskedFor() throws {
        let (dir, d, domain) = try scratch()
        #expect(LibraryReset.runIfPending(folder: dir, defaults: d, domain: domain) == false)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("library.sqlite").path))
        #expect(d.data(forKey: "prefs.v1") != nil)
    }

    @Test func eraseTheLibraryAndPreferencesOnTheNextLaunch() throws {
        let (dir, d, domain) = try scratch()
        LibraryReset.request(in: d)
        #expect(LibraryReset.runIfPending(folder: dir, defaults: d, domain: domain))
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
        #expect(d.data(forKey: "prefs.v1") == nil)
        #expect(!LibraryReset.isPending(in: d))                    // only once
        // A fresh library opens empty in the same place.
        #expect(try FeedStore(path: dir.appendingPathComponent("library.sqlite").path).feeds().isEmpty)
    }
}
