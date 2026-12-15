// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AppKit
import ImageIO
import CryptoKit
import ReaderCore

/// Small list thumbnails: fetched once, downscaled to 128px and kept in a capped disk cache
/// (Caches/Thumbnails). Tidy's cleanup empties it.
actor ThumbnailStore {
    static let shared = ThumbnailStore()
    static let maxBytes = 150 * 1024 * 1024
    static let pixelSize = 128

    nonisolated let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        // Inside the sandbox this is already the app's own Caches; outside it, keep to our own folder.
        let u = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "rocks.adro.lento")
            .appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    private let memory = NSCache<NSString, NSImage>()
    private var inFlight: [String: Task<NSImage?, Never>] = [:]
    private var failed: Set<String> = []

    nonisolated func file(for url: String) -> URL {
        let hash = SHA256.hash(data: Data(url.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash + ".jpg")
    }

    func image(for url: String) async -> NSImage? {
        if let m = memory.object(forKey: url as NSString) { return m }
        if failed.contains(url) { return nil }
        if let t = inFlight[url] { return await t.value }
        let path = file(for: url)
        let task = Task<NSImage?, Never>.detached(priority: .utility) {
            if let img = NSImage(contentsOf: path) { return img }
            guard let u = URL(string: ImageURL.upgrade(url)),
                  let (data, resp) = try? await URLSession.shared.data(for: {
                      var r = URLRequest(url: u, timeoutInterval: 15)
                      r.setValue(UserAgent.browser(), forHTTPHeaderField: "User-Agent")
                      return r
                  }()),
                  (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: ThumbnailStore.pixelSize,
                  ] as CFDictionary),
                  cg.width >= 24, cg.height >= 24 else { return nil }
            let rep = NSBitmapImageRep(cgImage: cg)
            try? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])?.write(to: path)
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        inFlight[url] = task
        let img = await task.value
        inFlight[url] = nil
        if let img { memory.setObject(img, forKey: url as NSString) } else { failed.insert(url) }
        return img
    }

    /// Keep the cache under its cap, oldest files first.
    nonisolated func trim() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        var entries = files.compactMap { f -> (URL, Date, Int)? in
            guard let v = try? f.resourceValues(forKeys: Set(keys)) else { return nil }
            return (f, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        guard total > Self.maxBytes else { return }
        entries.sort { $0.1 < $1.1 }
        for e in entries where total > Self.maxBytes {
            try? fm.removeItem(at: e.0); total -= e.2
        }
    }

    nonisolated var bytes: Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func clear() {
        memory.removeAllObjects(); failed = []
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
}

/// A rounded square thumbnail. Keeps its place while loading and steps aside if the picture fails.
struct ThumbnailView: View {
    @Environment(\.theme) var t
    let url: String
    let size: CGFloat
    @State var image: NSImage?
    @State var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .transition(.opacity)
            } else {
                t.p.soft
            }
        }
        .frame(width: failed ? 0 : size, height: failed ? 0 : size)
        .clipShape(RoundedRectangle(cornerRadius: Tok.Radius.inset))
        .overlay(RoundedRectangle(cornerRadius: Tok.Radius.inset).strokeBorder(failed ? .clear : t.p.hairline, lineWidth: 0.5))
        .task(id: url) {
            image = nil; failed = false
            let img = await ThumbnailStore.shared.image(for: url)
            withAnimation(Tok.Motion.out(Tok.Motion.quick)) { image = img; failed = img == nil }
        }
    }
}
