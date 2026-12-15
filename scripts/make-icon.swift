// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

// Draws the placeholder app icon (Poiesis zinc + slate accent) into an .iconset.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    NSColor(srgbRed: 0x18 / 255, green: 0x18 / 255, blue: 0x1b / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225).fill()
    // Three text lines, the first one accented: a page being read.
    let lineH = rect.height * 0.075
    let left = rect.minX + rect.width * 0.22
    let widths: [CGFloat] = [0.56, 0.46, 0.52]
    for (i, w) in widths.enumerated() {
        let y = rect.midY + rect.height * 0.12 - CGFloat(i) * rect.height * 0.17
        let color = i == 0 ? NSColor(srgbRed: 0x7a / 255, green: 0x97 / 255, blue: 0xb8 / 255, alpha: 1)
                           : NSColor(white: 0.92, alpha: i == 1 ? 0.9 : 0.6)
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: left, y: y, width: rect.width * w, height: lineH), xRadius: lineH / 2, yRadius: lineH / 2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
