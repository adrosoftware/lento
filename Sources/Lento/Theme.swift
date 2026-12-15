// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import AppKit

/// Colors for one mode, keyed like Poiesis's `--ps-*` tokens so the same theme JSON works in both apps.
struct Palette: Equatable {
    var bg, bgElev, bgSidebar, bgRail, bgHover, bgActive: Color
    var text, textMuted, textFaint, border, borderStrong: Color
    var accent, accentText, danger, gold, success: Color
    /// Derived like Poiesis chrome.css / frame.css.
    var sunken: Color { bgRail }
    var soft: Color { text.opacity(0.05) }
    var hairline: Color { text.opacity(0.09) }
    var pageFaint: Color { textFaint.mix(0.75, over: bg) }
    var isDarkPage: Bool { NSColor(bg).usingColorSpace(.sRGB).map { $0.brightnessComponent < 0.5 } ?? false }
    /// Text and icons on an accent fill (Bear-style selection pill): white when it reaches WCAG AA
    /// (4.5:1) on the theme's accent, otherwise near-black.
    var onAccent: Color { Palette.contrast(.white, accent) >= 4.5 ? .white : Color(white: 0.08) }
    /// The selected article row: the accent, softly.
    var accentSoft: Color { accent.opacity(isDarkPage ? 0.24 : 0.14) }

    static func luminance(_ c: Color) -> Double {
        guard let s = NSColor(c).usingColorSpace(.sRGB) else { return 0.5 }
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
    }

    static func contrast(_ a: Color, _ b: Color) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// Home cards: one step off the page (sidebar grey on white, zinc-900 on black).
    var card: Color { isDarkPage ? bgElev : bgSidebar }
    var selRow: Color { accent.mix(isDarkPage ? 0.16 : 0.09, over: bg) }

    static let tokenKeys = ["--ps-bg", "--ps-bg-elev", "--ps-bg-sidebar", "--ps-bg-rail", "--ps-bg-hover", "--ps-bg-active",
                            "--ps-text", "--ps-text-muted", "--ps-text-faint", "--ps-border", "--ps-border-strong",
                            "--ps-accent", "--ps-accent-text", "--ps-danger", "--ps-gold", "--ps-success"]

    /// Phi, the official Poiesis default (values from Poiesis tokens.css).
    static let phiLight: [String: String] = [
        "--ps-bg": "#ffffff", "--ps-bg-elev": "#ffffff", "--ps-bg-sidebar": "#fafafa", "--ps-bg-rail": "#f4f4f5",
        "--ps-bg-hover": "rgba(9, 9, 11, 0.05)", "--ps-bg-active": "rgba(9, 9, 11, 0.09)",
        "--ps-text": "#18181b", "--ps-text-muted": "#52525b", "--ps-text-faint": "#71717a",
        "--ps-border": "#e4e4e7", "--ps-border-strong": "#d4d4d8", "--ps-accent": "#475b78", "--ps-accent-text": "#ffffff",
        "--ps-danger": "#dc2626", "--ps-gold": "#ca8a04", "--ps-success": "#16a34a",
    ]
    static let phiDark: [String: String] = [
        "--ps-bg": "#000000", "--ps-bg-elev": "#18181b", "--ps-bg-sidebar": "#131316", "--ps-bg-rail": "#09090b",
        "--ps-bg-hover": "rgba(250, 250, 250, 0.06)", "--ps-bg-active": "rgba(250, 250, 250, 0.1)",
        "--ps-text": "#fafafa", "--ps-text-muted": "#a1a1aa", "--ps-text-faint": "#80808a",
        "--ps-border": "#27272a", "--ps-border-strong": "#3f3f46", "--ps-accent": "#7a97b8", "--ps-accent-text": "#18181b",
        "--ps-danger": "#f87171", "--ps-gold": "#fbbf24", "--ps-success": "#4ade80",
    ]

    init(_ tokens: [String: String], fallback: [String: String]) {
        func c(_ k: String) -> Color { CSSColor.parse(tokens[k] ?? "") ?? CSSColor.parse(fallback[k] ?? "") ?? .gray }
        bg = c("--ps-bg"); bgElev = c("--ps-bg-elev"); bgSidebar = c("--ps-bg-sidebar"); bgRail = c("--ps-bg-rail")
        bgHover = c("--ps-bg-hover"); bgActive = c("--ps-bg-active")
        text = c("--ps-text"); textMuted = c("--ps-text-muted"); textFaint = c("--ps-text-faint")
        border = c("--ps-border"); borderStrong = c("--ps-border-strong")
        accent = c("--ps-accent"); accentText = c("--ps-accent-text")
        danger = c("--ps-danger"); gold = c("--ps-gold"); success = c("--ps-success")
    }
}

/// The sidebar's own colors (Poiesis frame.css `--ps-side-*`). They always come from the theme:
/// a dark sidebar on a light page reads the palette's dark side, every other case the palette in force.
struct SidePalette: Equatable {
    var bg, border, text, faint, muted, strong, hover, sel, well, segOn, segOnText: Color

    static func make(dark: Bool, communityTheme: ThemeFile?, darkTokens: [String: String], lightTokens: [String: String], sidebarDark: Bool) -> SidePalette {
        let darkSide = !dark && sidebarDark
        if darkSide {
            // φ's own dark side (--ps-dark-*), or the dark half of a community theme.
            let tok = communityTheme?.dark
            let bg = tok.flatMap { CSSColor.parse($0["--ps-bg-sidebar"] ?? "") } ?? .hex(0x18181b)
            let text = tok.flatMap { CSSColor.parse($0["--ps-text"] ?? "") } ?? .hex(0xfafafa)
            let muted = tok.flatMap { CSSColor.parse($0["--ps-text-muted"] ?? "") } ?? .hex(0xa1a1aa)
            let faint = tok.flatMap { CSSColor.parse($0["--ps-text-faint"] ?? "") } ?? .hex(0x8e8e98)
            return SidePalette(bg: bg, border: .clear, text: text.mix(0.84, over: bg), faint: faint, muted: muted, strong: text,
                               hover: text.opacity(0.06), sel: text.opacity(0.10), well: text.opacity(0.07),
                               segOn: text, segOnText: bg)
        }
        let tokens = dark ? (communityTheme?.dark ?? Palette.phiDark) : (communityTheme?.light ?? Palette.phiLight)
        let p = Palette(tokens, fallback: dark ? Palette.phiDark : Palette.phiLight)
        return SidePalette(bg: p.bgSidebar, border: p.hairline, text: p.text.mix(0.84, over: p.bgSidebar), faint: p.textFaint,
                           muted: p.textMuted, strong: p.text, hover: p.text.opacity(0.05), sel: p.text.opacity(0.09),
                           well: p.text.opacity(0.06), segOn: dark ? p.borderStrong : p.bgElev, segOnText: p.text)
    }

    var isDark: Bool { NSColor(bg).usingColorSpace(.sRGB).map { $0.brightnessComponent < 0.5 } ?? false }
}

/// φ design tokens, from Poiesis BRAND.md, tokens.css and frame.css. Views take every size, corner,
/// duration and type role from here; nothing is hard-coded in a view.
enum Tok {
    /// 4-point grid.
    enum Space {
        static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16
        static let s5: CGFloat = 24, s6: CGFloat = 32, s7: CGFloat = 48
    }
    /// Three corner steps that nest: control, surface, sheet; a row inside a surface is `inset`.
    enum Radius {
        static let control: CGFloat = 8, surface: CGFloat = 12, sheet: CGFloat = 16
        static let inset: CGFloat = 6, sideRow: CGFloat = 6, small: CGFloat = 4
        static let padSurface: CGFloat = 6
        /// Bear-style selection pills (sidebar and article list).
        static let pill: CGFloat = 9
    }
    /// Short, eased out; zero under Reduce Motion.
    enum Motion {
        static let quick = 0.12, base = 0.18, calm = 0.32
        @MainActor static func out(_ d: Double) -> Animation {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .linear(duration: 0) : .timingCurve(0.22, 1, 0.36, 1, duration: d)
        }
    }
    /// Fixed layout sizes (points at 100% interface size).
    enum Size {
        static let sidebar: CGFloat = 240, pane: CGFloat = 320, pageMin: CGFloat = 420
        static let navRow: CGFloat = 34, titlebar: CGFloat = 52
        static let sideRow: CGFloat = 32, sideSubRow: CGFloat = 29, sideIcon: CGFloat = 16
        static let iconButton: CGFloat = 28, smallButton: CGFloat = 26, navButton: CGFloat = 24
        static let pageColumn: CGFloat = 700, readerTop: CGFloat = 72
        static let palette: CGFloat = 600, emptyIcon: CGFloat = 48
    }
    /// Type roles: size and weight, sans unless noted.
    enum Typo {
        static let sideRow: CGFloat = 13, sideSub: CGFloat = 12.5, sideLabel: CGFloat = 12, sideStatus: CGFloat = 11.5
        static let paneTitle: CGFloat = 19, paneMeta: CGFloat = 12
        static let rowTitle: CGFloat = 15, rowMeta: CGFloat = 12, rowExcerpt: CGFloat = 12.5
        static let pageTitle: CGFloat = 34, pageSubtitle: CGFloat = 14
        static let articleTitle: CGFloat = 30, readerTitle: CGFloat = 34
        static let section: CGFloat = 11, body: CGFloat = 13, small: CGFloat = 12, tiny: CGFloat = 11
        static let control: CGFloat = 12.5, sheetTitle: CGFloat = 19, emptyTitle: CGFloat = 17, emptyLine: CGFloat = 13.5
        static let sectionTracking: CGFloat = 0.13 // em
        static let excerptLine: CGFloat = 0.45     // em of extra leading
    }
    /// SF Symbols: one weight and rendering mode everywhere (Poiesis's line icons are 1.8 stroke).
    enum Icon {
        static let weight: Font.Weight = .regular
        static let side: CGFloat = 14, toolbar: CGFloat = 14, small: CGFloat = 11, inline: CGFloat = 12
    }
}

enum Elevation { case card, pop, sheet }

struct Theme: Equatable {
    var p: Palette
    var side: SidePalette
    var scale: CGFloat
    var dark: Bool

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size * scale, weight: weight) }
    /// Lora, φ's serif voice (bundled, SIL OFL), with New York as a fallback.
    func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if NSFont(name: "Lora-Regular", size: 12) != nil { return .custom("Lora", size: size * scale).weight(weight) }
        return .system(size: size * scale, weight: weight, design: .serif)
    }
    func icon(_ size: CGFloat = Tok.Icon.side) -> Font { .system(size: size * scale, weight: Tok.Icon.weight) }
    /// Uppercase section heading: 11pt semibold, 0.13em tracking, faint.
    func sectionTracking(_ size: CGFloat = Tok.Typo.section) -> CGFloat { size * scale * Tok.Typo.sectionTracking }
    func s(_ v: CGFloat) -> CGFloat { v * scale }

    static let fallback = Theme(p: Palette(Palette.phiLight, fallback: Palette.phiLight),
                                side: .make(dark: false, communityTheme: nil, darkTokens: [:], lightTokens: [:], sidebarDark: true),
                                scale: 1, dark: false)
}

extension View {
    /// Soft layered shadows with a half-point ring instead of 1px borders (BRAND.md → Elevation).
    func elevation(_ e: Elevation, _ t: Theme) -> some View {
        let ring = t.dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        let (r1, y1, o1, r2, y2, o2): (CGFloat, CGFloat, Double, CGFloat, CGFloat, Double) = switch e {
        case .card: (1.5, 1, t.dark ? 0 : 0.04, 0, 0, 0)
        case .pop: (3, 2, t.dark ? 0.3 : 0.05, 16, 12, t.dark ? 0.45 : 0.12)
        case .sheet: (6, 4, t.dark ? 0.35 : 0.06, 36, 28, t.dark ? 0.55 : 0.18)
        }
        return self
            .shadow(color: .black.opacity(o1), radius: r1, y: y1)
            .shadow(color: .black.opacity(o2), radius: r2, y: y2)
            .overlay(RoundedRectangle(cornerRadius: e == .sheet ? Tok.Radius.sheet : e == .pop ? Tok.Radius.surface : Tok.Radius.surface)
                .strokeBorder(ring, lineWidth: 0.5))
    }
}

extension EnvironmentValues {
    @Entry var theme: Theme = .fallback
}

extension Color {
    /// `color-mix(in srgb, self pct%, other)`.
    func mix(_ pct: Double, over other: Color) -> Color {
        guard let a = NSColor(self).usingColorSpace(.sRGB), let b = NSColor(other).usingColorSpace(.sRGB) else { return self }
        return Color(nsColor: b.blended(withFraction: pct, of: a) ?? a)
    }

    static func hex(_ v: UInt32, alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, opacity: alpha)
    }
}

/// Parses the CSS colors theme files use: #rgb, #rrggbb, #rrggbbaa, rgb(), rgba().
enum CSSColor {
    static func parse(_ raw: String) -> Color? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("#") {
            var h = String(s.dropFirst())
            if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
            guard let v = UInt64(h, radix: 16) else { return nil }
            if h.count == 6 { return .hex(UInt32(v)) }
            if h.count == 8 { return .hex(UInt32(v >> 8), alpha: Double(v & 0xff) / 255) }
            return nil
        }
        if s.hasPrefix("rgb") {
            guard let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")") else { return nil }
            let nums = s[s.index(after: open)..<close].split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" }).compactMap { Double($0) }
            guard nums.count >= 3 else { return nil }
            return Color(.sRGB, red: nums[0] / 255, green: nums[1] / 255, blue: nums[2] / 255, opacity: nums.count > 3 ? nums[3] : 1)
        }
        return nil
    }
}

/// A Poiesis-format theme file: `{ id, label, description, light: {--ps-*}, dark: {--ps-*} }`.
struct ThemeFile: Codable, Identifiable, Equatable {
    var id: String
    var label: String
    var description: String?
    var light: [String: String]?
    var dark: [String: String]?

    static let phi = ThemeFile(id: "phi", label: "Phi", description: "Neutral greys, pure white and black pages. The Poiesis default.",
                               light: Palette.phiLight, dark: Palette.phiDark)

    /// Poiesis's own presets, bundled in Contents/Resources/themes, in Poiesis's order.
    static let presetOrder = ["paper", "night", "sepia", "warm", "high-contrast"]

    /// Where Poiesis keeps the themes a writer installs (`<userData>/themes`).
    static var poiesisThemesFolder: URL {
        // The real home, not the sandbox container's.
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/poiesis/themes", isDirectory: true)
    }

    static let poiesisBookmarkKey = "poiesisThemesBookmark"

    /// The Poiesis themes folder the user granted, if any (a security-scoped bookmark, read-only).
    static var linkedPoiesisFolder: URL? {
        guard let d = UserDefaults.standard.data(forKey: poiesisBookmarkKey) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: d, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    static func decode(_ data: Data) -> ThemeFile? {
        guard var t = try? JSONDecoder().decode(ThemeFile.self, from: data), !t.id.isEmpty else { return nil }
        // Keep only colors Lento understands; anything else in the file is ignored.
        t.light = t.light?.filter { Palette.tokenKeys.contains($0.key) && CSSColor.parse($0.value) != nil }
        t.dark = t.dark?.filter { Palette.tokenKeys.contains($0.key) && CSSColor.parse($0.value) != nil }
        return t
    }

    static func files(in dir: URL) -> [ThemeFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { (try? Data(contentsOf: $0)).flatMap(decode) }
    }

    /// Phi, Poiesis's presets, themes imported into Lento, then the ones installed in Poiesis.
    /// Missing colors fall back to Phi.
    static func loadAll() -> [ThemeFile] {
        var out = [phi]
        func add(_ list: [ThemeFile]) { for t in list where !out.contains(where: { $0.id == t.id }) { out.append(t) } }
        if let dir = Bundle.main.resourceURL?.appendingPathComponent("themes") {
            add(files(in: dir).sorted { (presetOrder.firstIndex(of: $0.id) ?? 99) < (presetOrder.firstIndex(of: $1.id) ?? 99) })
        }
        add(files(in: AppPaths.themes))
        if let linked = linkedPoiesisFolder {
            let ok = linked.startAccessingSecurityScopedResource()
            add(files(in: linked))
            if ok { linked.stopAccessingSecurityScopedResource() }
        } else {
            add(files(in: poiesisThemesFolder)) // works when not sandboxed (debug builds)
        }
        return out
    }
}

enum AppPaths {
    /// The app's earlier working name and bundle id, migrated on first launch.
    static let legacyName = "Lector", legacyBundleID = "rocks.adro.lector"

    static var support: URL {
        if let custom = Launch.library {
            let u = URL(fileURLWithPath: custom)
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            return u
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let u = base.appendingPathComponent(appName)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Move a library and preferences left by the earlier working name, once. Never overwrites.
    static func migrateLegacy() {
        guard Launch.library == nil else { return }
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent(legacyName), new = base.appendingPathComponent(appName)
        if old != new, fm.fileExists(atPath: old.path) {
            let newDB = new.appendingPathComponent("library.sqlite")
            if !fm.fileExists(atPath: newDB.path) {
                if !fm.fileExists(atPath: new.path) {
                    try? fm.moveItem(at: old, to: new)
                } else {
                    // Merge item by item, keeping anything already in the new folder.
                    for item in (try? fm.contentsOfDirectory(atPath: old.path)) ?? [] where !fm.fileExists(atPath: new.appendingPathComponent(item).path) {
                        try? fm.moveItem(at: old.appendingPathComponent(item), to: new.appendingPathComponent(item))
                    }
                    if ((try? fm.contentsOfDirectory(atPath: old.path)) ?? []).isEmpty { try? fm.removeItem(at: old) }
                }
            }
        }
        if UserDefaults.standard.data(forKey: Prefs.key) == nil,
           let d = UserDefaults(suiteName: legacyBundleID)?.data(forKey: Prefs.key) {
            UserDefaults.standard.set(d, forKey: Prefs.key)
        }
    }
    static var themes: URL {
        let u = support.appendingPathComponent("themes")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var backups: URL {
        let u = support.appendingPathComponent("Backups")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var database: URL { support.appendingPathComponent("library.sqlite") }
    static var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Lento" }
}
