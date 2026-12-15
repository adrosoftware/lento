// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

#if DEBUG || LENTO_DEV
import SwiftUI
import ReaderCore

/// make dev / debug only: `-LentoPerf YES` runs a fixed script (toggle the sidebar, switch feeds,
/// open articles, a simulated refresh) and prints how long the main thread took for each step,
/// counted until SwiftUI has drawn the result. Then it quits.
@MainActor
enum PerfProbe {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "LentoPerf") }

    static func settle() async {
        await withCheckedContinuation { c in
            DispatchQueue.main.async { DispatchQueue.main.async { c.resume() } }
        }
    }

    static func time(_ action: () -> Void) async -> Double {
        let t0 = CACurrentMediaTime()
        action()
        await settle()
        return (CACurrentMediaTime() - t0) * 1000
    }

    static func report(_ name: String, _ ms: [Double]) {
        guard !ms.isEmpty else { print("PERF \(name): no samples"); return }
        let s = ms.sorted()
        let median = s[s.count / 2], worst = s.last ?? 0
        print(String(format: "PERF %-22@ median %7.1f ms   worst %7.1f ms   (n=%d)", name as NSString, median, worst, s.count))
    }

    /// `-LentoStress YES`: while the launch refresh runs, switch lists every 200 ms for 45 s (as a
    /// person clicking around would), then print the worst main-thread stall and how long each
    /// switch took. Then it quits.
    static func stress(_ model: AppModel) async {
        // Measure like a window in front: no App Nap while the probe runs.
        let nap = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Lento stress probe")
        defer { ProcessInfo.processInfo.endActivity(nap) }
        try? await Task.sleep(for: .seconds(1))
        var ms: [Double] = []
        let picks: [SidebarSelection] = [.window(.today), .window(.week), .window(.month), .starred, .window(.year)]
            + model.feeds.prefix(15).map { .feed($0.id) }
        let end = CACurrentMediaTime() + 45
        var i = 0
        let idle = UserDefaults.standard.bool(forKey: "LentoStressIdle")
        while CACurrentMediaTime() < end {
            if idle { try? await Task.sleep(for: .milliseconds(200)); continue }
            let pick = picks[i % picks.count]; i += 1
            ms.append(await time { model.selection = pick; if let a = model.articles.first { model.selectedArticleID = a.id } })
            try? await Task.sleep(for: .milliseconds(200))
        }
        report("switch + open article", ms)
        let s = HangWatchdog.shared.summary
        print(String(format: "STRESS worst main-thread stall %.0f ms, stalls over threshold: %d, refreshing at end: %@", s.worst, s.count, model.refreshing ? "yes" : "no"))
        exit(0)
    }

    static func run(_ model: AppModel) async {
        try? await Task.sleep(for: .seconds(4))
        var ms: [Double] = []
        for _ in 0..<8 { ms.append(await time { model.toggleSidebar() }) }
        report("sidebar toggle", ms)

        if let c = model.collections.first(where: { cid in model.feeds.contains { $0.collectionID == cid.id } }) {
            ms = []
            for _ in 0..<8 { ms.append(await time { model.toggleCollapsed(c.id) }) }
            report("collection open/close", ms)
        }

        let feeds = model.feeds.prefix(40).map(\.id)
        ms = []
        for id in feeds.prefix(12) { ms.append(await time { model.selection = .feed(id) }) }
        report("switch feed", ms)

        ms = []
        for w in [TimeWindow.today, .week, .month, .year, .today, .week] { ms.append(await time { model.selection = .window(w) }) }
        report("switch time window", ms)
        model.selection = .window(.year); model.scope = .all
        await settle()
        print("PERF list rows: \(model.articles.count)")

        ms = []
        for a in model.articles.prefix(12) {
            let v = await time { model.selectedArticleID = a.id }
            ms.append(v)
            if v > 300, let c = model.current { print("PERF slow article: \(c.title.prefix(50)) content \(c.content.count) full \(c.fullContent?.count ?? 0)") }
        }
        report("open article", ms)
        print("PERF open article each: " + ms.map { String(format: "%.0f", $0) }.joined(separator: " "))

        ms = []
        for id in model.feeds.map(\.id) {
            ms.append(await time { model.activity(id).loading = true })
            ms.append(await time { model.activity(id).loading = false })
        }
        report("refresh spinner update", ms)
        print(String(format: "PERF refresh spinners total %.0f ms for %d updates", ms.reduce(0, +), ms.count))
        NSApp.terminate(nil)
    }
}
#endif
