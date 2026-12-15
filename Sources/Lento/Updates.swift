// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import Combine
#if canImport(Sparkle)
import Sparkle
#endif

/// Updates for the Developer ID (DMG) build, through Sparkle. The Mac App Store build has no Sparkle
/// (the App Store updates it), and builds without a feed address in Info.plist (debug builds) leave
/// the updater off, so `available` is false and no update UI shows.
@MainActor @Observable
final class Updates {
    static let shared = Updates()

    private(set) var available = false
    private(set) var canCheck = false
    private(set) var lastChecked: Date?

    #if canImport(Sparkle)
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var watches: Set<AnyCancellable> = []
    private var updater: SPUUpdater? { controller?.updater }
    #endif

    private init() {
        #if canImport(Sparkle)
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller = c
        available = true
        canCheck = c.updater.canCheckForUpdates
        lastChecked = c.updater.lastUpdateCheckDate
        c.updater.publisher(for: \.canCheckForUpdates).receive(on: DispatchQueue.main)
            .sink { [weak self] v in self?.canCheck = v }.store(in: &watches)
        c.updater.publisher(for: \.lastUpdateCheckDate).receive(on: DispatchQueue.main)
            .sink { [weak self] d in self?.lastChecked = d }.store(in: &watches)
        #endif
    }

    func checkNow() {
        #if canImport(Sparkle)
        controller?.checkForUpdates(nil)
        #endif
    }

    var automaticallyChecks: Bool {
        get {
            access(keyPath: \.automaticallyChecks)
            #if canImport(Sparkle)
            return updater?.automaticallyChecksForUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyChecks) {
                #if canImport(Sparkle)
                updater?.automaticallyChecksForUpdates = newValue
                #endif
            }
        }
    }

    var automaticallyDownloads: Bool {
        get {
            access(keyPath: \.automaticallyDownloads)
            #if canImport(Sparkle)
            return updater?.automaticallyDownloadsUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyDownloads) {
                #if canImport(Sparkle)
                updater?.automaticallyDownloadsUpdates = newValue
                #endif
            }
        }
    }
}

/// Settings › General › Updates. Only in builds that update themselves.
struct UpdateSettings: View {
    @Environment(\.theme) var t
    @State private var updates = Updates.shared

    var body: some View {
        if updates.available {
            SettingsGroup(title: "Updates") {
                SettingsRow(label: "Check for updates automatically", hint: "Once a day. Lento asks before installing anything.") {
                    Toggle("", isOn: $updates.automaticallyChecks).toggleStyle(.ps).labelsHidden()
                }
                SettingsRow(label: "Download and install automatically", hint: "New versions install the next time Lento quits.") {
                    Toggle("", isOn: $updates.automaticallyDownloads).toggleStyle(.ps).labelsHidden()
                        .disabled(!updates.automaticallyChecks)
                }
                HStack(alignment: .firstTextBaseline, spacing: Tok.Space.s2) {
                    Text(status).font(t.font(12)).foregroundStyle(t.p.textMuted)
                    Spacer(minLength: 0)
                    PillButton(title: "Check Now", quiet: true) { updates.checkNow() }
                        .disabled(!updates.canCheck)
                }
                .padding(.vertical, Tok.Space.s2)
            }
        }
    }

    var status: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard let d = updates.lastChecked else { return "Lento \(v)." }
        return "Lento \(v). Last checked \(d.formatted(.relative(presentation: .named)))."
    }
}
