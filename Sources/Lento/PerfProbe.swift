// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

#if DEBUG || LENTO_DEV
import SwiftUI
import ReaderCore
import AI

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

    /// `-LentoStressListen YES`: opens the longest article and, for 30 s, moves Listen's paragraph
    /// mark every 120 ms (silently: no speech) while the unread count updates every 500 ms, as
    /// listening during a refresh does. Prints the cost of each step and the worst stall. Then it quits.
    static func stressListen(_ model: AppModel) async {
        let nap = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Lento listen probe")
        defer { ProcessInfo.processInfo.endActivity(nap) }
        try? await Task.sleep(for: .seconds(3))
        model.selection = .window(.year); model.scope = .all
        await settle()
        var longest: (id: Int64, n: Int)?
        for a in model.articles.prefix(150) {
            model.selectedArticleID = a.id
            await settle()
            if let c = model.current, let b = model.readyBlocks(for: c), b.count > (longest?.n ?? 0) { longest = (a.id, b.count) }
        }
        guard let pick = longest else { print("LISTEN no article"); exit(0) }
        model.selectedArticleID = pick.id
        try? await Task.sleep(for: .seconds(12))
        let pre = HangWatchdog.shared.summary
        print(String(format: "LISTEN before measuring: worst %.0f ms, stalls %d", pre.worst, pre.count))
        print("LISTEN article blocks: \(pick.n)"); fflush(stdout)
        try? await Task.sleep(for: .seconds(2))
        var mark: [Double] = [], badge: [Double] = []
        let end = CACurrentMediaTime() + 30
        var i = 0
        while CACurrentMediaTime() < end {
            let m = await time { model.listeningID = pick.id; model.listeningBlock = i % pick.n }
            if m > 100 { print("LISTEN slow mark move #\(i): \(Int(m)) ms") }
            mark.append(m)
            if i % 4 == 0 { badge.append(await time { model.updateBadge() }) }
            i += 1
            try? await Task.sleep(for: .milliseconds(120))
        }
        report("listen mark move", mark)
        report("unread count update", badge)
        let s = HangWatchdog.shared.summary
        print(String(format: "LISTEN worst main-thread stall %.0f ms, stalls over threshold: %d", s.worst, s.count))
        exit(0)
    }

    /// `-LentoImageAudit YES`: for every article with a list picture, checks that the reader can
    /// show a lead picture (from the body or the list's), and prints the ones it can't. Then quits.
    static func imageAudit(_ model: AppModel) async {
        try? await Task.sleep(for: .seconds(3))
        model.selection = .window(.year); model.scope = .all
        await settle()
        var checked = 0, bad = 0, inlineBad = 0
        for s in model.articles.prefix(300) {
            model.selectedArticleID = s.id
            for _ in 0..<40 { if let c = model.current, model.readyBlocks(for: c) != nil { break }; try? await Task.sleep(for: .milliseconds(50)) }
            guard let a = model.current, let b = model.readyBlocks(for: a) else { continue }
            let images = b.compactMap { if case .image(let u, _, let fb) = $0 { (u, fb) } else { nil } }
            for (u, fb) in images {
                var ok = false
                if let url = URL(string: u), await ReaderImages.shared.load(url) != nil { ok = true }
                if !ok, let fb, let url = URL(string: fb), await ReaderImages.shared.load(url) != nil { ok = true }
                if !ok { inlineBad += 1; print("IMG inline fails: \(a.title.prefix(50)) | \(u)") }
            }
            guard let list = s.imageURL else { continue }
            checked += 1
            var lead: String?
            if case .image(let u, _, _)? = b.first { lead = u } else { lead = a.imageURL }
            var ok = false
            if let l = lead, let url = URL(string: l), await ReaderImages.shared.load(url) != nil { ok = true }
            if !ok, let f = a.imageURL, let url = URL(string: f), await ReaderImages.shared.load(url) != nil { ok = true }
            if !ok { bad += 1; print("IMG no lead: \(a.title.prefix(50)) | list \(list) | lead \(lead ?? "nil") | current.imageURL \(a.imageURL ?? "nil")") }
        }
        print("IMG checked \(checked) with list pictures, \(bad) without a reader lead, \(inlineBad) inline failures")
        exit(0)
    }

    /// `-LentoAIProbe YES`: checks the local Ollama server and asks the set model one question,
    /// from inside the app (and its sandbox), printing what happens. Then quits.
    static func aiProbe(_ model: AppModel) async {
        let base = model.prefs.aiConfig?.baseURL ?? AIProviderKind.ollama.defaultBaseURL
        print("AIPROBE status: \(await Ollama.status(baseURL: base))")
        do {
            let r = try await model.aiProvider().chat(system: "Reply with the single word: ok", messages: [AIMessage(.user, "ping")], maxTokens: 16)
            print("AIPROBE answer from \(r.model): \(r.text)")
        } catch {
            print("AIPROBE error: \((error as? AIError)?.description ?? "\(error)")")
        }
        exit(0)
    }

    /// `-LentoAIEndToEnd YES`: key points, Describe a Smart Feed, Priority and Today so far with the
    /// set provider, each timed, then quits.
    static func aiEndToEnd(_ model: AppModel) async {
        try? await Task.sleep(for: .seconds(2))
        func line(_ s: String) { print("E2E " + s); fflush(stdout) }
        line("provider \(model.prefs.aiConfig?.kind.label ?? "none"), ready \(model.aiReady), apple \(AppleAI.status.plain)")
        model.selection = .window(.year)
        await settle()
        // Key points on the longest article in the list.
        let longest = model.articles.prefix(60).compactMap { model.store.article($0.id) }.max { $0.content.count < $1.content.count }
        if let a = longest {
            model.selectedArticleID = a.id
            await settle()
            let t0 = Date()
            await model.summarize(regenerate: true)
            line(String(format: "key points (%d chars of text): %.1f s · %@", model.summaryPayload(a).count, Date().timeIntervalSince(t0),
                        model.summaryError ?? (model.summary[a.id] ?? "").replacingOccurrences(of: "\n", with: " / ")))
        }
        var t0 = Date()
        let sentences = ["Articles about AI but not Air", "Poems about death or the night, but not anything with the word garden",
                         "Swift posts from this week", "Unread articles from Raven Shelf", "Long reads over 10 minutes",
                         "Anything mentioning Apple or macOS", "Starred articles about writing", "Posts with podcasts or audio",
                         "Titles that start with How", "Articles by Adro in the last 30 days"]
        var ok = 0
        for q in sentences {
            let t1 = Date()
            switch await model.draftSmartRule(q) {
            case .draft(let d):
                ok += 1
                let conds = d.rule.root.items.compactMap { item -> String? in
                    if case .condition(let c) = item { return "\(c.field.rawValue) \(c.op.rawValue) \(c.text)\(c.matchCase ? " Aa" : "")" }
                    return nil
                }
                line(String(format: "smart ok %.1f s · %@ → %@: %@", Date().timeIntervalSince(t1), q, d.name, conds.joined(separator: "; ")))
            case .failed(let e): line(String(format: "smart FAIL %.1f s · %@ → %@", Date().timeIntervalSince(t1), q, e))
            }
        }
        line(String(format: "smart feed: %d of %d in %.1f s", ok, sentences.count, Date().timeIntervalSince(t0)))
        t0 = Date()
        model.prefs.sortPriority = true
        await model.rankUnranked()
        if let t = model.toast { line("toast: \(t.text)") }
        line(String(format: "priority: %.1f s · %d ranked · %@", Date().timeIntervalSince(t0), model.priority.count,
                    model.priority.values.prefix(3).map { "\($0.score) \($0.reason)" }.joined(separator: " | ")))
        t0 = Date()
        await model.updateBrief(force: true)
        line(String(format: "brief: %.1f s · %d articles · %@", Date().timeIntervalSince(t0), model.brief?.seen.count ?? 0,
                    model.briefError ?? (model.brief?.headline ?? "none")))
        for th in model.brief?.themes ?? [] { line("  theme: \(th.title) | \(th.text) \(th.articleIDs)") }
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
