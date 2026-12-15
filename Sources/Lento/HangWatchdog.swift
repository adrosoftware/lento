// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import os

/// Times every turn of the main run loop (from waking up to going back to sleep). A turn longer
/// than 250 ms is a stall the person feels: it goes to the unified log (subsystem
/// rocks.adro.lento, category "hang") with what the app was doing. A turn that is still running
/// after 2 s is logged while it happens, so a freeze shows up even if it never ends.
/// `-LentoTraceHangs YES` also prints each one to stderr; `-LentoHangMS` changes the limit.
final class HangWatchdog: @unchecked Sendable {
    static let shared = HangWatchdog()
    private let log = Logger(subsystem: "rocks.adro.lento", category: "hang")
    private let lock = NSLock()
    private var activity = "main run loop"
    private var turnStart: UInt64?
    private var flaggedOngoing = false
    private(set) var worstMS = 0.0
    private(set) var stalls = 0
    private let trace = UserDefaults.standard.bool(forKey: "LentoTraceHangs")
    private let threshold: Double = {
        let ms = UserDefaults.standard.double(forKey: "LentoHangMS")
        return ms > 0 ? ms : 250
    }()
    var summary: (worst: Double, count: Int) { lock.withLock { (worstMS, stalls) } }

    /// What the main thread is doing now, so a stall names its cause.
    static func note(_ s: String) { shared.lock.withLock { shared.activity = s } }

    private func report(_ ms: Double, _ what: String, ongoing: Bool = false) {
        log.error("main thread \(ongoing ? "stuck for" : "stalled", privacy: .public) \(Int(ms), privacy: .public) ms during \(what, privacy: .public)")
        if trace { FileHandle.standardError.write("HANG \(Int(ms)) ms during \(what)\(ongoing ? " (ongoing)" : "")\n".data(using: .utf8)!) }
    }

    func start() {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue,
                                                          true, 0) { [self] _, act in
            let now = DispatchTime.now().uptimeNanoseconds
            if act == .afterWaiting {
                lock.withLock { turnStart = now; activity = "main run loop"; flaggedOngoing = false }
            } else {
                let done: (Double, String)? = lock.withLock {
                    defer { turnStart = nil }
                    guard let s = turnStart else { return nil }
                    let ms = Double(now - s) / 1e6
                    guard ms > threshold else { return nil }
                    worstMS = max(worstMS, ms); stalls += 1
                    return (ms, activity)
                }
                if let done { report(done.0, done.1) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)

        let t = Thread { [self] in
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                let stuck: (Double, String)? = lock.withLock {
                    guard let s = turnStart, !flaggedOngoing else { return nil }
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6
                    guard ms > 2000 else { return nil }
                    flaggedOngoing = true
                    return (ms, activity)
                }
                if let stuck { report(stuck.0, stuck.1, ongoing: true) }
            }
        }
        t.name = "Lento hang watchdog"
        t.qualityOfService = .utility
        t.start()
    }
}
