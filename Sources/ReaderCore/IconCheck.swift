// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit

/// Judges a downloaded site icon: draws it at 128 px and tells whether anything shows.
public enum IconCheck {
    /// Where to look for a site's icon. A feed-only host (feeds.example.com, rss.example.com) has no home page
    /// of its own, so its main site (www.example.com) is tried after it.
    public static func homePages(for site: URL) -> [URL] {
        guard let host = site.host?.lowercased() else { return [site] }
        var out = [site]
        for p in ["feeds.", "feed.", "rss.", "rssfeeds.", "rssfeed."] where host.hasPrefix(p) {
            let rest = String(host.dropFirst(p.count))
            if rest.contains("."), rest != "feedburner.com", let u = URL(string: "https://www.\(rest)/") { out.append(u) }
        }
        return out
    }

    public struct Look: @unchecked Sendable { public let image: NSImage; public let png: Data?; public let darkInk: Bool }

    /// Draw an icon at 128 px (picking the best size from an ICO, drawing an SVG), and judge it:
    /// nil when it is too small or almost nothing shows; dark ink when its visible pixels are dark on a clear ground.
    public static func inspect(_ data: Data) -> Look? {
        guard let src = NSImage(data: data), src.size.width >= 1 else { return nil }
        let largest = src.representations.map { max($0.pixelsWide, $0.pixelsHigh) }.max() ?? 0
        guard largest == 0 || largest >= 16 else { return nil } // 0: vector (SVG/PDF)
        let n = 128
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        src.draw(in: NSRect(x: 0, y: 0, width: n, height: n), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let px = rep.bitmapData else { return nil }
        var visible = 0, clear = 0
        var lum = 0.0
        var colours = Set<UInt32>()
        for i in stride(from: 0, to: n * n * 4, by: 4) {
            let a = Double(px[i + 3]) / 255
            if a < 0.1 { clear += 1; continue }
            visible += 1
            // Premultiplied: undo it for a fair brightness.
            let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
            lum += 0.2126 * r + 0.7152 * g + 0.0722 * b
            if colours.count < 64 { colours.insert(UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2])) }
        }
        let total = Double(n * n)
        // Almost nothing drawn, or one flat colour filling the square with no mark on it.
        if Double(visible) / total < 0.04 { return nil }
        if colours.count <= 1 && clear == 0 { return nil }
        let meanLum = visible > 0 ? lum / Double(visible) : 0
        let dark = meanLum < 0.22 && Double(clear) / total > 0.15
        let img = NSImage(size: NSSize(width: n, height: n))
        img.addRepresentation(rep)
        return Look(image: img, png: rep.representation(using: .png, properties: [:]), darkInk: dark)
    }

}
