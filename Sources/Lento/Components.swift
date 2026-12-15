// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ReaderCore

/// Poiesis segmented control (`.ps-seg`): a sunken well, the chosen option lifted onto the page colour.
struct Segmented<T: Hashable>: View {
    @Environment(\.theme) var t
    let options: [(T, String)]
    @Binding var value: T
    var onSide = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (v, label) = options[i]
                let on = v == value
                Button { withAnimation(Tok.Motion.out(Tok.Motion.quick)) { value = v } } label: {
                    Text(label)
                        .font(t.font(Tok.Typo.control, on ? .semibold : .regular))
                        .foregroundStyle(on ? (onSide ? t.side.segOnText : t.p.text) : (onSide ? t.side.muted : t.p.textMuted))
                        .padding(.horizontal, t.s(Tok.Space.s2)).padding(.vertical, t.s(5))
                        .background(on ? (onSide ? t.side.segOn : t.p.bg) : .clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(onSide ? t.side.well : t.p.sunken, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
    }
}

/// Today / Week / Month above a feed, collection or Smart Feed: an optional narrowing. None picked
/// shows everything; picking the one that's on again lets it go.
struct ScopeBar: View {
    @Binding var scope: TimeWindow
    var body: some View {
        Segmented(options: TimeWindow.scopes.map { ($0, $0.shortLabel) },
                  value: Binding(get: { scope }, set: { scope = scope.toggled($0) }))
    }
}

/// Uppercase, tracked, faint: Poiesis's section heading (`.ps-pane-label`, home cards).
struct SectionLabel<Trailing: View>: View {
    @Environment(\.theme) var t
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title; self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(t.font(Tok.Typo.section, .semibold)).tracking(t.sectionTracking())
                .foregroundStyle(t.p.textFaint)
            Spacer(minLength: Tok.Space.s2)
            trailing
        }
    }
}

/// A Poiesis home card: page-elevated surface, 12pt corners, 16pt padding.
struct Card<Content: View>: View {
    @Environment(\.theme) var t
    var padding: CGFloat = Tok.Space.s4
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s3) { content }
            .padding(t.s(padding))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
    }
}

/// Settings group: section label, then rows on a card.
extension EnvironmentValues {
    /// Inside the Settings modal, groups and rows are flat (Poiesis `.ps-settings-group`, `.ps-setting-row`)
    /// rather than on cards.
    @Entry var settingsFlat = false
}

struct SettingsGroup<Content: View>: View {
    @Environment(\.theme) var t
    @Environment(\.settingsFlat) var flat
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        if flat {
            VStack(alignment: .leading, spacing: 0) {
                Text(title.uppercased())
                    .font(t.font(12, .bold)).tracking(12 * 0.06).foregroundStyle(t.p.textFaint)
                    .padding(.bottom, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(t.p.border).frame(height: 1) }
                    .padding(.bottom, 6)
                content
            }
            .padding(.bottom, t.s(20))
        } else {
            carded
        }
    }

    var carded: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            SectionLabel(title).padding(.horizontal, Tok.Space.s1)
            VStack(spacing: 0) { content }
                .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
        }
        .padding(.bottom, Tok.Space.s5)
    }
}

struct SettingsRow<Control: View>: View {
    @Environment(\.theme) var t
    @Environment(\.settingsFlat) var flat
    let label: String
    var hint: String? = nil
    var last = false
    @ViewBuilder var control: Control

    var body: some View {
        if flat {
            // `.ps-setting-row`: label and hint on the left, a fixed 224pt column for the control.
            HStack(alignment: .center, spacing: Tok.Space.s4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(t.font(14)).foregroundStyle(t.p.text)
                    if let hint {
                        Text(hint).font(t.font(12)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Tok.Space.s2) { Spacer(minLength: 0); control }
                    .frame(minWidth: t.s(224), alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, Tok.Space.s2)
        } else {
            carded
        }
    }

    var carded: some View {
        HStack(alignment: .center, spacing: Tok.Space.s4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                if let hint {
                    Text(hint).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Tok.Space.s3)
            control
        }
        .padding(.horizontal, Tok.Space.s4).padding(.vertical, t.s(Tok.Space.s3))
        .overlay(alignment: .bottom) {
            Rectangle().fill(t.p.hairline).frame(height: 1).padding(.horizontal, Tok.Space.s4)
        }
    }
}

/// 26pt square icon button (`.ps-pagebar-btn`): faint until hovered or pressed.
struct PlainIconButton: View {
    @Environment(\.theme) var t
    let symbol: String
    var help: String = ""
    var active = false
    var tint: Color? = nil
    var onSide = false
    var size: CGFloat = Tok.Size.smallButton
    let action: () -> Void
    @State var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(t.icon(Tok.Icon.toolbar))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint ?? (active || hover ? (onSide ? t.side.strong : t.p.text) : (onSide ? t.side.muted : t.p.pageFaint)))
                .frame(width: t.s(size), height: t.s(size))
                .background(hover || active ? (onSide ? t.side.hover : t.p.sunken) : .clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { h in withAnimation(Tok.Motion.out(Tok.Motion.quick)) { hover = h } }
    }
}

/// Text button. Primary: accent fill. Default: sunken. Quiet: outline (`.ps-pickempty-btn`).
struct PillButton: View {
    @Environment(\.theme) var t
    let title: String
    var icon: String? = nil
    var primary = false
    var danger = false
    var quiet = false
    let action: () -> Void
    @State var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tok.Space.s1 + 2) {
                if let icon { Image(systemName: icon).font(t.icon(Tok.Icon.inline)) }
                Text(title).font(t.font(Tok.Typo.body, primary ? .semibold : .medium))
            }
            .foregroundStyle(primary ? t.p.accentText : danger ? t.p.danger : t.p.text)
            .padding(.horizontal, t.s(14)).padding(.vertical, t.s(7))
            .background(background, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
            .overlay { if quiet { RoundedRectangle(cornerRadius: Tok.Radius.control).strokeBorder(t.p.border) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Tok.Motion.out(Tok.Motion.quick)) { hover = h } }
    }

    var background: Color {
        if primary { return hover ? t.p.accent.opacity(0.9) : t.p.accent }
        if quiet { return hover ? t.p.bgHover : .clear }
        return hover ? t.p.bgActive : t.p.sunken
    }
}

/// Poiesis empty state (`.ps-pickempty`): a soft round icon, a title, one line, one quiet button.
struct EmptyState: View {
    @Environment(\.theme) var t
    let icon: String
    let title: String
    var line: String? = nil
    var button: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Tok.Space.s3 - 2) {
            Image(systemName: icon).font(t.icon(20)).symbolRenderingMode(.hierarchical).foregroundStyle(t.p.textMuted)
                .frame(width: t.s(Tok.Size.emptyIcon), height: t.s(Tok.Size.emptyIcon))
                .background(t.p.sunken, in: Circle())
            Text(title).font(t.font(Tok.Typo.emptyTitle, .semibold)).foregroundStyle(t.p.text).padding(.top, Tok.Space.s1)
            if let line {
                Text(line).font(t.font(Tok.Typo.emptyLine)).foregroundStyle(t.p.textMuted).multilineTextAlignment(.center)
            }
            if let button, let action { PillButton(title: button, quiet: true, action: action).padding(.top, 6) }
        }
        .frame(maxWidth: 340)
        .padding(Tok.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Hairline text field (`.ps-pagebar-search`): 26pt tall, 7pt corners.
struct SearchField: View {
    @Environment(\.theme) var t
    let placeholder: String
    @Binding var text: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(t.icon(Tok.Icon.small)).foregroundStyle(t.p.pageFaint)
            TextField(placeholder, text: $text).textFieldStyle(.plain).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text)
            if let trailing { trailing }
        }
        .padding(.horizontal, Tok.Space.s2).frame(height: t.s(Tok.Size.smallButton))
        .background(t.p.bg, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(t.p.border))
    }
}

/// Comma-separated tag editing with suggestions.
struct TagEditor: View {
    @Environment(\.theme) var t
    let all: [Tag]
    @State var text: String
    let onCommit: ([String]) -> Void

    init(all: [Tag], current: [Tag], onCommit: @escaping ([String]) -> Void) {
        self.all = all
        _text = State(initialValue: current.map(\.name).joined(separator: ", "))
        self.onCommit = onCommit
    }

    var names: [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            TextField("tag, another tag", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { onCommit(names) }
            let used = Set(names.map { $0.lowercased() })
            let suggestions = all.filter { !used.contains($0.name.lowercased()) }.prefix(12)
            if !suggestions.isEmpty {
                FlowLayout(spacing: Tok.Space.s1 + 2) {
                    ForEach(Array(suggestions)) { tag in
                        Button {
                            text = (names + [tag.name]).joined(separator: ", ")
                        } label: {
                            TagChip(name: tag.name)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct TagChips: View {
    @Environment(\.theme) var t
    let tags: [Tag]
    var body: some View {
        FlowLayout(spacing: Tok.Space.s1 + 2) {
            ForEach(tags) { tag in
                TagChip(name: tag.name)
            }
        }
    }
}

/// `#tag` pill, hairline outline like Poiesis's tag card.
struct TagChip: View {
    @Environment(\.theme) var t
    let name: String
    var body: some View {
        Text("#" + name).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
            .padding(.horizontal, Tok.Space.s2).padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(t.p.borderStrong))
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxW, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

/// A small grid of SF Symbols plus a field for any symbol name.
struct IconPicker: View {
    @Environment(\.theme) var t
    @State var custom = ""
    let onPick: (String) -> Void

    static let symbols = ["folder", "tray", "newspaper", "book", "books.vertical", "bookmark", "star", "heart", "flame",
                          "bolt", "leaf", "globe", "laptopcomputer", "cpu", "terminal", "swift", "paintbrush", "pencil",
                          "camera", "music.note", "film", "gamecontroller", "sportscourt", "cart", "briefcase", "chart.line.uptrend.xyaxis",
                          "building.columns", "graduationcap", "flask", "atom", "brain", "lightbulb", "hammer", "wrench.and.screwdriver",
                          "airplane", "car", "fork.knife", "cup.and.saucer", "house", "person.2", "sparkles", "moon", "sun.max",
                          "cloud", "mountain.2", "tree", "pawprint", "headphones", "mic", "magazine", "doc.text", "archivebox"]

    var current: String? = nil

    /// A symbol name macOS actually has.
    static func exists(_ name: String) -> Bool { NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil }

    var body: some View {
        IconBrowser(selected: current ?? "", columns: 9, height: t.s(300), onPick: onPick)
            .padding(Tok.Space.s4)
            .frame(width: t.s(380))
            .background(t.p.bgElev)
    }
}

struct IconCell: View {
    @Environment(\.theme) var t
    let symbol: String
    let on: Bool
    let action: () -> Void
    @State var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(t.icon()).foregroundStyle(on ? t.p.accent : hover ? t.p.text : t.p.textMuted)
                .frame(maxWidth: .infinity).frame(height: t.s(32))
                .background(on ? t.p.accent.opacity(0.14) : hover ? t.p.soft : .clear, in: RoundedRectangle(cornerRadius: t.s(7), style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(symbol).onHover { hover = $0 }
    }
}

extension Date {
    var shortRelative: String {
        let secs = Date().timeIntervalSince(self)
        if secs < 60 { return "now" }
        if secs < 3600 { return "\(Int(secs / 60))m" }
        if secs < 86_400 { return "\(Int(secs / 3600))h" }
        if secs < 7 * 86_400 { return "\(Int(secs / 86_400))d" }
        return formatted(.dateTime.month(.abbreviated).day())
    }
    var longDate: String { formatted(date: .long, time: .shortened) }
}

func byteString(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

/// The app's mark, the three lines of its icon drawn as a template shape: it takes the foreground
/// colour, so it is right in light, dark and on the dark sidebar. The first line is the accent only
/// when `accent` is given.
struct LogoMark: View {
    var accent: Color? = nil

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let bar = h * 0.16
            let widths: [CGFloat] = [0.92, 0.72, 0.84]
            VStack(alignment: .leading, spacing: (h - bar * 3) / 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(i == 0 && accent != nil ? AnyShapeStyle(accent!) : AnyShapeStyle(.foreground))
                        .opacity(i == 2 ? 0.7 : 1)
                        .frame(width: w * widths[i], height: bar)
                }
            }
            .frame(width: w, height: h, alignment: .leading)
        }
    }
}

/// The mark as a small monochrome tile (the icon's rounded square with its lines knocked out), like
/// Poiesis's mono φ beside the vault name. Template: takes the foreground colour.
struct LogoTile: View {
    /// The colour behind the tile; the lines are drawn in it, so they read as cut out.
    let cut: Color
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.24).fill(.foreground)
                LogoMark().frame(width: s * 0.56, height: s * 0.44).foregroundStyle(cut)
            }
            .frame(width: s, height: s)
        }
    }
}

/// The full-colour app icon, for the welcome screen, About and empty states.
struct AppIconImage: View {
    var size: CGFloat = 64
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().interpolation(.high)
            .frame(width: size, height: size)
    }
}


/// Poiesis's switch (`.ps-toggle`): 38×22, accent when on, the strong border colour when off.
struct PSToggleStyle: ToggleStyle {
    @Environment(\.theme) var t
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? t.p.accent : t.p.borderStrong)
                Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
            }
            .frame(width: 38, height: 22)
            .animation(Tok.Motion.out(Tok.Motion.quick), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

extension ToggleStyle where Self == PSToggleStyle {
    static var ps: PSToggleStyle { PSToggleStyle() }
}
