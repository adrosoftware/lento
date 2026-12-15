// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import Foundation
import Testing
@testable import ReaderCore

@Suite struct IconDiscoveryTests {
    let base = URL(string: "https://www.nasa.gov/")!

    @Test func picksTheLargestDeclaredIconFirst() {
        let html = """
        <link rel="apple-touch-icon" sizes="57x57" href="/a-57.png">
        <link rel="apple-touch-icon" sizes="180x180" href="/a-180.png">
        <link rel="icon" sizes="16x16" type="image/png" href="/f-16.png">
        <link rel="icon" sizes="192x192" href="/f-192.png">
        <link rel="mask-icon" href="/mask.svg" color="#000">
        """
        let urls = HTML.discoverIcons(html, baseURL: base).map(\.path)
        #expect(urls == ["/f-192.png", "/a-180.png", "/a-57.png", "/mask.svg", "/f-16.png"])
        #expect(HTML.discoverIcon(html, baseURL: base)?.path == "/f-192.png")
    }

    @Test func skipsInlineDataIcons() {
        let html = #"<link rel="icon" href="data:image/svg+xml,<svg/>"><link rel="shortcut icon" href="/favicon.ico">"#
        #expect(HTML.discoverIcons(html, baseURL: base).map(\.path) == ["/favicon.ico"])
    }

    @Test func feedOnlyHostsAlsoTryTheMainSite() {
        #expect(IconCheck.homePages(for: URL(string: "https://rss.cbc.ca/")!).map(\.host) == ["rss.cbc.ca", "www.cbc.ca"])
        #expect(IconCheck.homePages(for: URL(string: "https://feeds.feedburner.com/")!).count == 1)
        #expect(IconCheck.homePages(for: URL(string: "https://www.nasa.gov/")!).count == 1)
    }

    func png(_ size: Int, draw: (NSRect) -> Void) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: size * 4, bitsPerPixel: 32)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    @Test func rejectsBlankAndTinyIcons() {
        // NASA's /favicon.ico: 16 fully clear pixels. Its /apple-touch-icon.png: 1 pixel.
        #expect(IconCheck.inspect(png(16) { _ in }) == nil)
        #expect(IconCheck.inspect(png(1) { r in NSColor.red.setFill(); r.fill() }) == nil)
    }

    @Test func keepsARealIconAndSpotsDarkInk() {
        let colourful = png(64) { r in NSColor.systemBlue.setFill(); NSBezierPath(ovalIn: r).fill()
                                       NSColor.white.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 20, dy: 20)).fill() }
        let look = IconCheck.inspect(colourful)
        #expect(look != nil)
        #expect(look?.darkInk == false)
        let darkMark = png(64) { r in NSColor.black.setFill(); NSBezierPath(rect: r.insetBy(dx: 16, dy: 16)).fill() }
        #expect(IconCheck.inspect(darkMark)?.darkInk == true)
    }
}
