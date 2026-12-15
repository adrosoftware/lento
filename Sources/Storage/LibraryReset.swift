// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// "Reset Lento…": the reader asks for it, the app relaunches, and the erasing happens on the next
/// launch before the library is opened, so nothing still running can write a file back.
public enum LibraryReset {
    static let pendingKey = "resetPending"

    /// Ask for a reset on the next launch.
    public static func request(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingKey)
        defaults.synchronize()
    }

    public static func isPending(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: pendingKey) }

    /// If a reset was asked for: delete everything in `folder` (library, themes, backups, favicons)
    /// and every preference in `domain`. Returns true when it erased.
    @discardableResult
    public static func runIfPending(folder: URL, defaults: UserDefaults = .standard, domain: String) -> Bool {
        guard isPending(in: defaults) else { return false }
        erase(folder: folder)
        defaults.removePersistentDomain(forName: domain)
        defaults.removeObject(forKey: pendingKey)
        defaults.synchronize()
        return true
    }

    static func erase(folder: URL) {
        let fm = FileManager.default
        for item in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? [] {
            try? fm.removeItem(at: item)
        }
    }
}
