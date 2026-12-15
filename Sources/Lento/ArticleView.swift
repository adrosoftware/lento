// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import ImageIO
import ReaderCore
import AI

/// Scroll target for the paragraph Listen is reading.
struct ListenAnchor: Hashable { let block: Int }

/// The bar beside the paragraph Listen is reading.
struct ListenMark: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let index: Int

    var body: some View {
        let on = model.listeningBlock == index
        ZStack {
            if on {
                Capsule().fill(t.p.accent.opacity(0.55)).frame(width: 3)
                    .offset(x: -t.s(14)).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: on)
    }
}

/// Scrolls to the paragraph Listen is reading. Its own view, so only it watches Listen.
struct ListenFollower: View {
    @Environment(AppModel.self) var model
    let proxy: ScrollViewProxy
    let articleID: Int64

    var body: some View {
        Color.clear.onChange(of: model.listeningBlock) { _, now in
            guard let now, model.listeningID == articleID else { return }
            withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(ListenAnchor(block: now), anchor: UnitPoint(x: 0.5, y: 0.3)) }
        }
    }
}

/// Renders article HTML as calm text blocks.
struct ArticleBody: View, Equatable {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let blocks: [ContentBlock]
    /// Each shown block's position in the article's full block list, which Listen counts in
    /// (the lead picture and its caption are shown above the body, not in it).
    let positions: [Int]
    /// Stands for the blocks when SwiftUI asks whether the body changed: comparing the blocks
    /// themselves means comparing every paragraph's text, on every update of the reader.
    let key: Int

    init(blocks: [(Int, ContentBlock)], article: Int64) {
        self.blocks = blocks.map(\.1)
        self.positions = blocks.map(\.0)
        let blocks = self.blocks
        var h = Hasher()
        h.combine(article)
        h.combine(blocks.count)
        h.combine(positions.first)
        for b in blocks.prefix(3) { h.combine(b.plainLength) }
        for b in blocks.suffix(3) { h.combine(b.plainLength) }
        key = h.finalize()
    }

    nonisolated static func == (a: ArticleBody, b: ArticleBody) -> Bool { a.key == b.key }

    var bodyFont: Font {
        let size = model.prefs.readerSize
        return model.prefs.readerFont == .serif ? t.serif(size) : t.font(size - 1)
    }

    // Reader conventions (Safari Reader and other readers): ~68 characters a line (set by the column),
    // line height about 1.6, paragraphs 0.9em apart with no indent, headings clearly below the title.
    var size: Double { model.prefs.readerSize }
    var leading: CGFloat { t.s(size * 0.42) }

    var body: some View {
        VStack(alignment: .leading, spacing: t.s(size * 0.9)) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                block(b, at: positions[i])
                    // Listen marks the paragraph it is reading with a quiet bar in the margin. The
                    // mark watches Listen on its own, so the article's text isn't rebuilt each time.
                    .overlay(alignment: .leading) { ListenMark(index: positions[i]) }
                    .id(ListenAnchor(block: positions[i]))
                    .padding(.top, extraSpace(before: b, index: i))
            }
        }
        .textSelection(.enabled)
        .tint(t.p.accent)
    }

    /// Headings get more room above than below; pictures and tables a little more than text.
    func extraSpace(before b: ContentBlock, index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        switch b {
        case .heading: return t.s(size * 0.6)
        case .paragraph(let p) where p.plain.contains("\n"):
            // Stanza after stanza: a clearer gap than between prose paragraphs.
            if case .paragraph(let q) = blocks[index - 1], q.plain.contains("\n") || q.plain.count < 70 { return t.s(size * 0.45) }
            return 0
        case .image, .table, .code, .embed: return t.s(size * 0.3)
        default: return 0
        }
    }

    /// Text with its links styled as links (accent, a light underline) and tagged so `LinkHover`
    /// can show the pointing hand over them.
    func rich(_ i: Inline, key: String = "") -> Text {
        // Find in article marks its matches (only while the find bar is open).
        let text = key.isEmpty ? i.text : find.marked(i.text, key: key, soft: findSoft, strong: findStrong)
        guard text.runs.contains(where: { $0.link != nil }) else { return Text(text) }
        var out = Text(verbatim: "")
        for run in text.runs {
            var piece = AttributedString(text[run.range])
            if let url = run.link {
                piece.foregroundColor = t.p.accent
                piece.underlineStyle = Text.LineStyle(pattern: .solid, color: t.p.accent.opacity(0.45))
                out = out + Text(piece).customAttribute(LinkRun(url: url))
            } else {
                out = out + Text(piece)
            }
        }
        return out
    }

    var find: ArticleFind { ArticleFind.shared }
    var findSoft: Color { Color.yellow.opacity(0.35) }
    var findStrong: Color { Color.orange.opacity(0.75) }

    @ViewBuilder func block(_ b: ContentBlock, at pos: Int) -> some View {
        switch b {
        case .heading(let s, let level):
            rich(s, key: "\(pos)").font(headingFont(level)).foregroundStyle(t.p.text).lineSpacing(t.s(2))
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let s):
            rich(s, key: "\(pos)").font(bodyFont).lineSpacing(leading).foregroundStyle(t.p.text)
                .fixedSize(horizontal: false, vertical: true).modifier(LinkHover())
        case .quote(let s):
            rich(s, key: "\(pos)").font(bodyFont).lineSpacing(leading).foregroundStyle(t.p.textMuted).modifier(LinkHover())
                .padding(.leading, t.s(size * 0.9))
                .overlay(alignment: .leading) { Rectangle().fill(t.p.borderStrong).frame(width: 2) }
        case .listItem(let s, let number):
            HStack(alignment: .firstTextBaseline, spacing: t.s(size * 0.5)) {
                Text(number.map { "\($0)." } ?? "•").font(bodyFont).monospacedDigit().foregroundStyle(t.p.textFaint)
                    .frame(width: t.s(size * 1.3), alignment: .trailing)
                rich(s, key: "\(pos)").font(bodyFont).lineSpacing(leading).foregroundStyle(t.p.text).modifier(LinkHover())
            }
            .padding(.top, -t.s(size * 0.45))   // list items sit closer together than paragraphs
        case .caption(let s):
            rich(s, key: "\(pos)").font(t.font(size - 5)).foregroundStyle(t.p.textFaint).lineSpacing(t.s(2)).modifier(LinkHover())
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, t.s(size)).padding(.top, -t.s(size * 0.5))
        case .rule:
            Rectangle().fill(t.p.border).frame(width: t.s(48), height: 1).frame(maxWidth: .infinity).padding(.vertical, t.s(size * 0.4))
        case .code(let s):
            ScrollView(.horizontal, showsIndicators: true) {
                Text(find.marked(s, key: "\(pos)", soft: findSoft, strong: findStrong)).font(.system(size: t.s(size - 5), design: .monospaced)).foregroundStyle(t.p.text)
                    .lineSpacing(t.s(3)).fixedSize().padding(Tok.Space.s3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.p.soft, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
        case .image(let url, let alt, let fallback):
            if model.prefs.showImages, let u = URL(string: url) {
                ArticleImage(url: u, alt: alt, fallback: fallback.flatMap(URL.init(string:)))
            }
        case .embed(let url):
            if let u = URL(string: url) { EmbedCard(url: u) }
        case .gap:
            EmptyView()
        case .table(let rows, let header):
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: t.s(size * 0.9), verticalSpacing: t.s(size * 0.35)) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { c, cell in
                                rich(cell, key: "\(pos).\(r).\(c)").font(t.font(size - 3, header && r == 0 ? .semibold : .regular))
                                    .foregroundStyle(header && r == 0 ? t.p.text : t.p.textMuted)
                                    .frame(maxWidth: t.s(260), alignment: .leading)
                            }
                        }
                        if header && r == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .padding(.vertical, Tok.Space.s1)
            }
        }
    }

    func headingFont(_ level: Int) -> Font {
        switch level {
        case ...2: return t.font(size * 1.22, .semibold)
        case 3: return t.font(size * 1.08, .semibold)
        default: return t.font(size, .semibold)
        }
    }
}

/// The article header in Lento's own style: favicon and feed name (a link to the feed page), the
/// title in the reading serif, and one faint line with author, date and reading time.
struct ArticleHeader: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article

    var body: some View {
        let feed = model.feed(article.feedID)
        VStack(alignment: .leading, spacing: 0) {
            Button { model.openFeed(article.feedID) } label: {
                HStack(spacing: 6) {
                    if let f = feed {
                        FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 16)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Text(feed?.displayTitle ?? article.feedTitle).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textMuted)
                }
            }.buttonStyle(.plain).help("Open feed page").linkCursor()
            Text(ArticleFind.shared.marked(article.title.isEmpty ? "Untitled" : article.title, key: "t",
                                           soft: Color.yellow.opacity(0.35), strong: Color.orange.opacity(0.75)))
                .font(t.serif(Tok.Typo.articleTitle, .bold)).foregroundStyle(t.p.text)
                .lineSpacing(t.s(2)).textSelection(.enabled)
                .padding(.top, Tok.Space.s3)
            HStack(spacing: Tok.Space.s2) {
                if let s = model.authorPhotos[article.id], let u = URL(string: s) {
                    AuthorPhoto(url: u)
                }
                Text(([article.author, article.date.longDate].compactMap { $0 } + readTime).joined(separator: " · "))
                    .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
            }
            .padding(.top, Tok.Space.s2)
        }
    }

    var readTime: [String] {
        let w = model.readyWords(for: article)
        return w > 0 ? ["\(readingMinutes(words: w)) min read"] : []
    }
}

/// The author's photo by the byline: a small circle, hidden until it loads (and if it fails).
struct AuthorPhoto: View {
    @Environment(\.theme) var t
    let url: URL
    @State var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: t.s(22), height: t.s(22)).clipShape(Circle())
                    .overlay(Circle().strokeBorder(t.p.hairline))
            }
        }
        .task(id: url) { image = await ReaderImages.shared.load(url) }
    }
}

/// A video, post or song the article embeds: a tidy card that opens it (no iframes in the reader).
struct EmbedCard: View {
    @Environment(\.theme) var t
    let url: URL

    var kind: (name: String, icon: String) {
        let h = (url.host ?? "").lowercased()
        if h.contains("youtu") { return ("YouTube", "play.rectangle.fill") }
        if h.contains("vimeo") { return ("Vimeo", "play.rectangle.fill") }
        if h.contains("spotify") || h.contains("soundcloud") || h.contains("music.apple") { return ("Listen", "music.note") }
        if h.contains("podcasts.apple") { return ("Podcast", "waveform") }
        if h.contains("twitter") || h == "x.com" || h.contains("bsky") || h.contains("mastodon") || h.contains("instagram") || h.contains("tiktok") { return ("Post", "text.bubble") }
        return ("Embedded media", "play.rectangle")
    }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: Tok.Space.s3) {
                Image(systemName: kind.icon).font(.system(size: t.s(18))).foregroundStyle(t.p.accent)
                    .frame(width: t.s(36), height: t.s(36)).background(t.p.soft, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.name).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                    Text((url.host ?? "") + url.path).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(t.p.textFaint)
            }
            .padding(Tok.Space.s3)
            .background(t.p.card, in: RoundedRectangle(cornerRadius: Tok.Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Tok.Radius.surface).strokeBorder(t.p.border))
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
        .linkCursor()
    }
}

/// An inline picture: never wider than the column, rounded, and quiet while it loads. Big pictures are
/// downsampled (feeds link 6000-pixel originals). If it fails, it tries the fallback guess once, then
/// disappears (no broken-image icon).
struct ArticleImage: View {
    @Environment(\.theme) var t
    let url: URL
    let alt: String
    var fallback: URL? = nil
    /// The article's lead picture: the full column, at an even shape.
    var lead = false
    @State var image: NSImage?
    @State var failed = false

    /// Pixels across (images are kept at half their pixel size in points, for Retina).
    var pixelWidth: CGFloat { (image?.size.width ?? 0) * 2 }

    var body: some View {
        Group {
            if let image {
                if lead && pixelWidth >= 600 {
                    // Full column; natural shape, kept between 16:9 and 4:5 (cropped from the centre).
                    let ratio = min(max(image.size.width / max(image.size.height, 1), 0.8), 16.0 / 9.0)
                    Color.clear.aspectRatio(ratio, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                        .clipShape(RoundedRectangle(cornerRadius: t.s(8), style: .continuous))
                        .accessibilityLabel(alt)
                } else {
                    // Small pictures show at their own size (never blown up); big ones fit the column.
                    let natural = pixelWidth < 800 ? pixelWidth / (lead ? 1 : 1.25) : image.size.width
                    Image(nsImage: image).resizable().aspectRatio(image.size, contentMode: .fit)
                        .frame(maxWidth: min(natural, 1400))
                        .clipShape(RoundedRectangle(cornerRadius: t.s(8), style: .continuous))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(alt)
                }
            } else if !failed {
                RoundedRectangle(cornerRadius: Tok.Radius.control).fill(t.p.soft).frame(height: t.s(120))
            }
        }
        .task(id: url) {
            image = nil; failed = false
            // Twice: a picture that fails on a slow or dropped connection usually loads a moment later.
            for attempt in 0..<2 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
                if Task.isCancelled { return }
                if let img = await ReaderImages.shared.load(url) {
                    // A lead taken from the body can be an icon or a badge: the list's picture is better then.
                    if lead, img.size.width * 2 < 300, let fb = fallback, let big = await ReaderImages.shared.load(fb),
                       big.size.width > img.size.width { image = big; return }
                    image = img; return
                }
                if let fb = fallback, let img = await ReaderImages.shared.load(fb) { image = img; return }
            }
            // A load cut short because the picture changed (the text arrived) isn't a failure.
            if !Task.isCancelled { failed = true }
        }
    }
}

/// Loads reader pictures, downsampled to at most 2400 pixels, with a small memory cache.
actor ReaderImages {
    static let shared = ReaderImages()
    private let cache = NSCache<NSURL, NSImage>()

    func load(_ url: URL) async -> NSImage? {
        if let c = cache.object(forKey: url as NSURL) { return c }
        // Ask for a bigger copy first when the address names a small size; fall back to the original.
        if let big = ImageURL.larger(url.absoluteString).flatMap(URL.init(string:)), big != url, let img = await fetch(big) {
            cache.setObject(img, forKey: url as NSURL)
            return img
        }
        guard let img = await fetch(url) else { return nil }
        cache.setObject(img, forKey: url as NSURL)
        return img
    }

    private func fetch(_ url: URL) async -> NSImage? {
        var req = URLRequest(url: URL(string: ImageURL.upgrade(url.absoluteString)) ?? url, timeoutInterval: 20)
        req.setValue(UserAgent.browser(), forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              ((resp as? HTTPURLResponse)?.statusCode ?? 200) < 400,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 2400]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary), cg.width >= 8, cg.height >= 8 else { return nil }
        // Points: show at half the pixel size for crisp Retina pictures.
        return NSImage(cgImage: cg, size: NSSize(width: Double(cg.width) / 2, height: Double(cg.height) / 2))
    }
}

struct ArticleView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    /// Where the title ends, in the article's own coordinates; past it the slim title bar shows.
    @State var titleBottom: CGFloat = 220

    var blocks: [ContentBlock] {
        model.readyBlocks(for: article) ?? []
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if ArticleFind.shared.isOpen { FindBar() }
            if model.showingWeb, let u = article.originalURL {
                WebArticleView(url: u)
            } else {
                readerScroll
            }
        }
        .background(t.p.bg)
        .popover(isPresented: $model.tagSheetForArticle) {
            VStack(alignment: .leading, spacing: Tok.Space.s3) {
                Text("Tags for this article").font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
                TagEditor(all: model.tags, current: model.currentTags) { names in
                    model.setArticleTags(names); model.tagSheetForArticle = false
                }
                Text("Press Return to save.").font(t.font(Tok.Typo.tiny)).foregroundStyle(t.p.textFaint)
            }
            .padding(Tok.Space.s4).frame(width: 300)
        }
    }

    /// The lead picture: the first block when the text opens with one (with its caption), else the
    /// item's picture from the feed or page (the one the list shows), so a thumbnail always has its picture
    /// in the article too. The same picture further down the text is then left out.
    func leadImage(_ b: [ContentBlock]) -> (url: URL, caption: Inline?, fromBody: Bool)? {
        guard model.prefs.showImages else { return nil }
        if case .image(let s, _, _)? = b.first, let u = URL(string: s) {
            if b.count > 1, case .caption(let c) = b[1] { return (u, c, true) }
            return (u, nil, true)
        }
        if let s = article.imageURL, let u = URL(string: s) {
            return (u, article.imageCaption.map { Inline(AttributedString($0)) }, false)
        }
        return nil
    }

    /// The body's blocks with their positions in the full list: the lead picture (and its
    /// caption) is shown above the body, so it's left out here.
    func bodyBlocks(_ b: [ContentBlock]) -> [(Int, ContentBlock)] {
        let all = Array(b.enumerated()).map { ($0.offset, $0.element) }
        guard let lead = leadImage(b) else { return all }
        if lead.fromBody { return Array(all.dropFirst(lead.caption == nil ? 1 : 2)) }
        return Self.withoutPicture(lead.url.absoluteString, from: all)
    }

    /// The blocks without the given picture (and its caption), where the text repeats the lead.
    static func withoutPicture(_ url: String, from b: [(Int, ContentBlock)]) -> [(Int, ContentBlock)] {
        guard let i = b.firstIndex(where: { if case .image(let s, _, _) = $0.1 { ImageURL.same(s, url) } else { false } }) else { return b }
        var out = b
        if i + 1 < out.count, case .caption = out[i + 1].1 { out.remove(at: i + 1) }
        out.remove(at: i)
        return out
    }

    var readerScroll: some View {
        let b = blocks
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ReaderScrollAnchor().frame(width: 0, height: 0)
                    ArticleHeader(article: article)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(StickyTitle.space)).maxY } action: { titleBottom = $0 }
                    AlsoIn(article: article).padding(.top, Tok.Space.s3)
                    if let lead = leadImage(b) {
                        ArticleImage(url: lead.url, alt: article.title,
                                     fallback: lead.fromBody ? article.imageURL.flatMap(URL.init(string:)) : nil, lead: true)
                            .padding(.top, Tok.Space.s5)
                        if let c = lead.caption {
                            Text(c.text).font(t.font(model.prefs.readerSize - 5)).foregroundStyle(t.p.textFaint)
                                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, Tok.Space.s2)
                        }
                    }
                    if !model.currentTags.isEmpty { TagChips(tags: model.currentTags).padding(.top, Tok.Space.s3) }
                    if article.isAudio, let u = article.enclosureURL.flatMap(URL.init(string:)) {
                        PillButton(title: "Play Episode", icon: "play.fill", quiet: true) { NSWorkspace.shared.open(u) }
                            .padding(.top, Tok.Space.s4)
                    }
                    SummaryCard(article: article).padding(.top, Tok.Space.s4)
                    TextSourceNote(article: article).padding(.top, Tok.Space.s4)
                    ArticleBody(blocks: bodyBlocks(b), article: article.id).equatable().padding(.top, Tok.Space.s4)
                    OriginalFooter(article: article, words: model.readyWords(for: article)).padding(.top, Tok.Space.s6)
                    Color.clear.frame(height: Tok.Space.s7)
                }
                .frame(maxWidth: t.s(CGFloat(model.prefs.readerChars) * model.prefs.readerSize * 0.52), alignment: .leading)
                .padding(.horizontal, Tok.Space.s6).padding(.top, Tok.Space.s5)
                .frame(maxWidth: .infinity)
                .coordinateSpace(.named(StickyTitle.space))
            }
            .modifier(StickyTitle(article: article, titleBottom: titleBottom))
            // Listen keeps the paragraph it reads in view, a third of the way down.
            .background { ListenFollower(proxy: proxy, articleID: article.id) }
            .background { FindFollower(proxy: proxy, article: article, blocks: bodyBlocks(b)) }
        }
    }

}

/// One quiet line saying where the text came from, while it loads and after.
struct TextSourceNote: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article

    var body: some View {
        let mode = model.textMode(article.feedID)
        if model.fullTextLoading.contains(article.id) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Loading the full article from \(article.domain ?? "the site")…")
            }
            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
        } else if mode != .feed, article.fullContent != nil {
            HStack(spacing: 6) {
                Image(systemName: "doc.text").font(t.icon(Tok.Icon.small))
                Text("Full article loaded from \(article.domain ?? "the site")")
                if mode == .automatic {
                    Text("·")
                    Button("Show feed text") { model.setTextMode(.feed, feedID: article.feedID) }
                        .buttonStyle(.plain).foregroundStyle(t.p.textMuted).linkCursor()
                }
            }
            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
        }
    }
}

/// Reader | Web, a small Poiesis segmented control.
struct ModeToggle: View {
    @Environment(\.theme) var t
    let web: Bool
    let toggle: () -> Void
    var body: some View {
        HStack(spacing: 2) {
            seg("Reader", on: !web)
            seg("Web", on: web)
        }
        .padding(2)
        .background(t.p.sunken, in: RoundedRectangle(cornerRadius: Tok.Radius.control))
    }
    func seg(_ label: String, on: Bool) -> some View {
        Button { if !on { toggle() } } label: {
            Text(label).font(t.font(Tok.Typo.small, on ? .semibold : .regular))
                .foregroundStyle(on ? t.p.text : t.p.textMuted)
                .padding(.horizontal, t.s(10)).frame(height: t.s(22))
                .background(on ? t.p.bgElev : .clear, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
                .shadow(color: .black.opacity(on && !t.dark ? 0.06 : 0), radius: 1, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Under every article: where it came from. When the feed only carries a teaser (or a members-only
/// note), say so plainly and offer the original.
struct OriginalFooter: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    let words: Int

    var body: some View {
        if let domain = article.domain {
            if words < 40 {
                Card {
                    Text("The feed only has a preview of this one.")
                        .font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.text)
                    Text("Read the rest on \(domain), here or in your browser.")
                        .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted)
                    HStack(spacing: Tok.Space.s2) {
                        PillButton(title: "Show Web Page", icon: "globe", primary: true) { model.toggleWebMode() }.linkCursor()
                        PillButton(title: "Open in Browser", icon: "arrow.up.right") { model.openInBrowser() }.linkCursor()
                    }
                    .padding(.top, Tok.Space.s2)
                }
            } else {
                VStack(alignment: .leading, spacing: Tok.Space.s3) {
                    Rectangle().fill(t.p.hairline).frame(height: 1)
                    Button { model.openInBrowser() } label: {
                        HStack(spacing: 6) {
                            Text("Open original").font(t.font(Tok.Typo.small, .medium))
                            Text(domain).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                            Image(systemName: "arrow.up.right").font(t.icon(Tok.Icon.small))
                        }
                        .foregroundStyle(t.p.textMuted).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Open in your browser (⌘O)").linkCursor()
                }
            }
        }
    }
}

/// Key points above (never instead of) the article: a soft tinted box in the UI font, marked
/// with the AI sparkle and the model's name. Only there when you asked for it.
struct SummaryCard: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    @State var shimmer = false

    var body: some View {
        if model.summaryConsentPending == article.id {
            box { consent }
        } else if model.summarizing.contains(article.id) {
            box {
                header(folded: false)
                VStack(alignment: .leading, spacing: t.s(7)) {
                    ForEach([0.92, 0.78, 0.86], id: \.self) { w in
                        GeometryReader { g in
                            Capsule().fill(t.p.textFaint.opacity(shimmer ? 0.22 : 0.1)).frame(width: g.size.width * w, height: t.s(8))
                        }.frame(height: t.s(8))
                    }
                }
                .padding(.top, t.s(2))
                .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { shimmer = true } }
            }
        } else if let s = model.summary[article.id] {
            let folded = model.summaryFolded.contains(article.id)
            box {
                header(folded: folded)
                if !folded {
                    let points = AIPrompts.keyPoints(s)
                    VStack(alignment: .leading, spacing: t.s(6)) {
                        ForEach(Array((points.isEmpty ? [s] : points).enumerated()), id: \.offset) { _, p in
                            HStack(alignment: .firstTextBaseline, spacing: t.s(8)) {
                                Circle().fill(t.p.accent.opacity(0.7)).frame(width: t.s(4.5), height: t.s(4.5))
                                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + t.s(4) }
                                Text(p).font(t.font(Tok.Typo.body)).foregroundStyle(t.p.text).lineSpacing(t.s(2))
                                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                        }
                    }
                    footer
                }
            }
        } else if let e = model.summaryError, model.current?.id == article.id {
            box {
                header(folded: false)
                HStack(alignment: .firstTextBaseline, spacing: t.s(6)) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(t.p.textFaint)
                    Text(e).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Tok.Space.s3) {
                    link("Try Again") { Task { await model.summarize(regenerate: true) } }
                    link("Hide") { model.summaryError = nil }
                }
            }
        }
    }

    func box<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: t.s(10)) { c() }
            .padding(.horizontal, t.s(18)).padding(.vertical, t.s(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.p.accent.opacity(t.dark ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: t.s(14), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: t.s(14), style: .continuous).strokeBorder(t.p.accent.opacity(0.12)))
    }

    func header(folded: Bool) -> some View {
        Button {
            if model.summary[article.id] != nil {
                if folded { model.summaryFolded.remove(article.id) } else { model.summaryFolded.insert(article.id) }
            }
        } label: {
            HStack(spacing: t.s(6)) {
                Image(systemName: "sparkle").font(.system(size: t.s(10), weight: .semibold)).foregroundStyle(t.p.accent)
                Text("Key points").font(t.font(Tok.Typo.small, .semibold)).foregroundStyle(t.p.textMuted)
                Spacer()
                if model.summary[article.id] != nil {
                    Image(systemName: "chevron.right").font(.system(size: t.s(9), weight: .semibold)).foregroundStyle(t.p.textFaint)
                        .rotationEffect(.degrees(folded ? 0 : 90))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(folded ? "Show key points" : "Fold")
    }

    var footer: some View {
        HStack(spacing: t.s(6)) {
            Text(modelName).foregroundStyle(t.p.textFaint)
            Text("·").foregroundStyle(t.p.textFaint)
            link("Regenerate") { Task { await model.summarize(regenerate: true) } }
            Text("·").foregroundStyle(t.p.textFaint)
            link("Hide") { model.summary[article.id] = nil; model.summaryFolded.remove(article.id) }
        }
        .font(t.font(Tok.Typo.tiny))
        .padding(.top, t.s(2))
    }

    var modelName: String {
        model.summaryModel[article.id] ?? model.prefs.aiConfig?.model ?? "AI"
    }

    func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.plain).font(t.font(Tok.Typo.tiny, .medium)).foregroundStyle(t.p.accent).linkCursor()
    }

    @ViewBuilder var consent: some View {
        let payload = model.summaryPayload(article)
        let provider = model.prefs.aiConfig.map { "\($0.kind.label) (\($0.model))" } ?? "your AI provider"
        header(folded: false)
        Text("This sends the article's title and text (about \(payload.split(separator: " ").count) words) to \(provider). Nothing else from your library is sent. Lento asks this once.")
            .font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text).fixedSize(horizontal: false, vertical: true)
        ScrollView { Text("Title: \(article.title)\n\n\(payload)").font(.system(size: t.s(Tok.Typo.tiny), design: .monospaced)).foregroundStyle(t.p.textMuted).frame(maxWidth: .infinity, alignment: .leading) }
            .frame(maxHeight: 120)
            .padding(Tok.Space.s2).background(t.p.bg, in: RoundedRectangle(cornerRadius: Tok.Radius.inset))
        HStack {
            PillButton(title: "Send and Get Key Points", primary: true) {
                model.prefs.aiSummaryConsent = true
                model.summaryConsentPending = nil
                Task { await model.summarize() }
            }
            PillButton(title: "Cancel") { model.summaryConsentPending = nil }
        }
    }
}

/// Reading mode: only title, author, date and text in one centred column.
struct ReaderView: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    @State var titleBottom: CGFloat = 220

    var blocks: [ContentBlock] {
        model.readyBlocks(for: article) ?? []
    }

    /// The article's lead picture: an image enclosure, or the first picture near the top.
    func lead(_ b: [ContentBlock]) -> (url: URL, index: Int?)? {
        guard model.prefs.showImages else { return nil }
        if let i = b.prefix(4).firstIndex(where: { if case .image = $0 { true } else { false } }),
           case .image(let s, _, _) = b[i], let u = URL(string: s) { return (u, i) }
        if (article.enclosureType ?? "").hasPrefix("image"), let u = article.enclosureURL.flatMap(URL.init(string:)) { return (u, nil) }
        if let u = article.imageURL.flatMap(URL.init(string:)) { return (u, nil) }
        return nil
    }

    var body: some View {
        let all = blocks
        let leadImage = lead(all)
        // With positions in the full list, which Listen counts in.
        var b = Array(all.enumerated()).map { ($0.offset, $0.element) }
        if let i = leadImage?.index { b.remove(at: i) } else if let l = leadImage { b = ArticleView.withoutPicture(l.url.absoluteString, from: b) }
        let feed = model.feed(article.feedID)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ReaderScrollAnchor().frame(width: 0, height: 0)
                    HStack(spacing: t.s(8)) {
                        if let f = feed {
                            FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 18)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Text(feed?.displayTitle ?? article.feedTitle).font(t.font(Tok.Typo.body, .medium)).foregroundStyle(t.p.textMuted)
                        if let d = article.domain, d != (feed?.displayTitle ?? "").lowercased() {
                            Text(d).font(t.font(Tok.Typo.small)).foregroundStyle(t.p.pageFaint)
                        }
                    }
                    .id("top")
                    Text(article.title).font(t.serif(Tok.Typo.readerTitle, .bold)).foregroundStyle(t.p.text).padding(.top, Tok.Space.s4)
                        .lineSpacing(t.s(2)).textSelection(.enabled)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(StickyTitle.space)).maxY } action: { titleBottom = $0 }
                    Text([article.author, article.date.formatted(date: .long, time: .omitted), "\(readingMinutes(words: model.readyWords(for: article))) min read"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(t.font(Tok.Typo.body)).foregroundStyle(t.p.textFaint).padding(.top, Tok.Space.s3)
                    if let l = leadImage {
                        ArticleImage(url: l.url, alt: article.title,
                                     fallback: l.index != nil ? article.imageURL.flatMap(URL.init(string:)) : nil, lead: true)
                            .padding(.top, Tok.Space.s6)
                        if l.index == nil, let c = article.imageCaption {
                            Text(c).font(t.font(model.prefs.readerSize - 5)).foregroundStyle(t.p.textFaint)
                                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, Tok.Space.s2)
                        }
                    }
                    TextSourceNote(article: article).padding(.top, Tok.Space.s5)
                    ArticleBody(blocks: b, article: article.id).equatable().padding(.top, Tok.Space.s4)
                    OriginalFooter(article: article, words: model.readyWords(for: article)).padding(.top, Tok.Space.s7)
                    Color.clear.frame(height: Tok.Space.s7 * 2)
                }
                .frame(maxWidth: t.s(CGFloat(model.prefs.readerChars) * model.prefs.readerSize * 0.52), alignment: .leading)
                .padding(.horizontal, Tok.Space.s6)
                .padding(.top, Tok.Size.readerTop)
                .frame(maxWidth: .infinity)
                .coordinateSpace(.named(StickyTitle.space))
            }
            .scrollIndicators(.never)
            // Reading Mode fills the window, title bar included: keep clear of the window buttons.
            .modifier(StickyTitle(article: article, titleBottom: titleBottom, windowTop: true))
            .onChange(of: article.id) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        .background(t.p.bg)
    }
}


/// Marks a link inside a Text, so its place in the laid-out text can be found.
struct LinkRun: TextAttribute { let url: URL }

/// The pointing hand over the links of a Text. Selectable text sets the I-beam through AppKit cursor
/// rectangles, which win over SwiftUI's pointer style, so the link areas get cursor rectangles of their
/// own from a see-through AppKit view laid over the text (it takes no clicks).
struct LinkHover: ViewModifier {
    @State var rects: [CGRect] = []

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(Text.LayoutKey.self) { v in
                MainActor.assumeIsolated {
                    let r = Self.linkRects(in: v.map(\.layout))
                    if r != rects { rects = r }
                }
            }
            .overlay { if !rects.isEmpty { LinkCursorAreas(rects: rects) } }
    }

    static func linkRects(in layouts: [Text.Layout]) -> [CGRect] {
        var out: [CGRect] = []
        for layout in layouts {
            for line in layout {
                for run in line where run[LinkRun.self] != nil {
                    out.append(run.typographicBounds.rect.insetBy(dx: 0, dy: -2))
                }
            }
        }
        return out
    }

    static func isLink(at p: CGPoint, in layouts: [Text.Layout]) -> Bool {
        for layout in layouts {
            for line in layout {
                for run in line where run[LinkRun.self] != nil {
                    if run.typographicBounds.rect.insetBy(dx: 0, dy: -2).contains(p) { return true }
                }
            }
        }
        return false
    }
}

/// Pointing-hand cursor rectangles over the given areas; clicks and scrolling pass straight through.
struct LinkCursorAreas: NSViewRepresentable {
    let rects: [CGRect]

    final class AreaView: NSView {
        var rects: [CGRect] = [] { didSet { if rects != oldValue { window?.invalidateCursorRects(for: self) } } }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func resetCursorRects() {
            for r in rects { addCursorRect(r.intersection(bounds), cursor: .pointingHand) }
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.invalidateCursorRects(for: self) }

        // Selectable text also sets the I-beam on every mouse move, after cursor rectangles have run,
        // so over a link the hand is set again on each move, and once more after the text view's turn.
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
        private func overLink(_ e: NSEvent) -> Bool {
            let p = convert(e.locationInWindow, from: nil)
            return rects.contains { $0.contains(p) }
        }
        override func mouseMoved(with e: NSEvent) {
            super.mouseMoved(with: e)
            guard overLink(e) else { return }
            NSCursor.pointingHand.set()
            DispatchQueue.main.async { NSCursor.pointingHand.set() }
        }
        override func cursorUpdate(with e: NSEvent) {
            if overLink(e) { NSCursor.pointingHand.set() } else { super.cursorUpdate(with: e) }
        }
        override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); window?.invalidateCursorRects(for: self) }
    }

    func makeNSView(context: Context) -> AreaView { let v = AreaView(); v.rects = rects; return v }
    func updateNSView(_ v: AreaView, context: Context) { v.rects = rects }
}

/// Once the article's title has scrolled away, a slim bar at the top of the reader keeps the source and
/// the title in view. Clicking it goes back to the top. Only a yes/no crosses from scrolling to SwiftUI,
/// so scrolling doesn't redraw anything until the title actually leaves or comes back.
struct StickyTitle: ViewModifier {
    static let space = "articleContent"
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t
    let article: Article
    let titleBottom: CGFloat
    /// At the very top of the window (Reading Mode): room for the window buttons, text centred.
    var windowTop = false
    @State var shown = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y + g.contentInsets.top > titleBottom } action: { _, past in
                withAnimation(.easeOut(duration: 0.16)) { shown = past }
            }
            .onChange(of: article.id) { _, _ in shown = false }
            .overlay(alignment: .top) {
                if shown { bar.transition(.move(edge: .top).combined(with: .opacity)) }
            }
    }

    /// Twice the distance from the window's top to the middle of its close button.
    static func windowButtonsBand() -> CGFloat {
        guard let w = NSApp.keyWindow ?? NSApp.mainWindow, let b = w.standardWindowButton(.closeButton),
              let content = w.contentView else { return 52 }
        let mid = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil).y
        let fromTop = content.frame.height - mid
        return fromTop > 4 && fromTop < 60 ? (fromTop * 2).rounded() : 52
    }

    var bar: some View {
        let feed = model.feed(article.feedID)
        return Button { ReaderScroller.shared.scroll(.top) } label: {
            HStack(spacing: t.s(8)) {
                if let f = feed {
                    FeedIcon(iconURL: f.iconURL, siteURL: f.siteURL, feedURL: f.url, title: f.displayTitle, size: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                Text(feed?.displayTitle ?? article.feedTitle)
                    .font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textMuted).lineLimit(1).fixedSize()
                Text("·").font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textFaint)
                Text(article.title.isEmpty ? "Untitled" : article.title)
                    .font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text).lineLimit(1).truncationMode(.tail)
                if !windowTop { Spacer(minLength: 0) }
            }
            // In Reading Mode the bar is the window's title line: as tall as the band the window buttons sit in,
            // with the text on the same centre line as them.
            .padding(.horizontal, windowTop ? t.s(88) : Tok.Space.s5)
            .frame(height: windowTop ? Self.windowButtonsBand() : t.s(34))
            .frame(maxWidth: .infinity)
            .background(t.p.bg.opacity(0.94))
            .background(.ultraThinMaterial)
            .overlay(alignment: .bottom) { Rectangle().fill(t.p.border).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Back to the top")
    }
}
