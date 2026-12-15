// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Repairs common feed and page defects after parsing, so every article reaches the reader as the
/// same small set of clean blocks: no empty paragraphs, no sharing widgets or "appeared first on"
/// footers, no repeated title, sane heading levels, credits as captions, and embeds as link cards.
public enum Normalize {
    public static func article(_ input: [ContentBlock], title: String, author: String? = nil, fromSite: Bool = false) -> [ContentBlock] {
        var b = stanzas(input)
        if fromSite { b = Readable.trimChrome(b, title: title) }
        b = b.filter { !isEmpty($0) && !isWidget($0) && !isAvatar($0) }
        b = dropRepeatedTitle(b, title: title)
        b = dropMetadataLine(b, author: author)
        b = dropFooters(b)
        b = headings(b)
        b = captions(b)
        b = b.map(embed)
        b = Readable.dedupe(b, dropLabels: fromSite)
        return b.isEmpty ? input.filter { $0 != .gap } : b
    }

    /// Poems posted one line per paragraph with empty `<p><br></p>` between stanzas: each stanza
    /// becomes one paragraph with line breaks, so lines sit at line spacing and stanzas at paragraph
    /// spacing. Prose with stray gaps just loses the gaps.
    static func stanzas(_ b: [ContentBlock]) -> [ContentBlock] {
        guard b.contains(.gap) else { return b }
        let lines = b.compactMap { if case .paragraph(let s) = $0 { s.plain } else { nil } }
        let avg = lines.isEmpty ? 999 : lines.reduce(0) { $0 + $1.count } / lines.count
        let verse = lines.count >= 4 && avg <= 70 && lines.filter { $0.count > 110 }.count * 5 <= lines.count
        guard verse else { return b.filter { $0 != .gap } }
        var out: [ContentBlock] = []
        var stanza: [Inline] = []
        func flush() {
            guard !stanza.isEmpty else { return }
            var a = AttributedString()
            for (i, l) in stanza.enumerated() { if i > 0 { a.append(AttributedString("\n")) }; a.append(l.text) }
            out.append(.paragraph(Inline(a))); stanza = []
        }
        for blk in b {
            switch blk {
            case .paragraph(let s): stanza.append(s)
            case .gap: flush()
            default: flush(); out.append(blk)
            }
        }
        flush()
        return out
    }

    /// The author's photo, if the article carries one (it's taken out of the text and shown by the byline).
    public static func authorPhoto(_ blocks: [ContentBlock]) -> String? {
        for b in blocks.prefix(12) where isAvatar(b) { if case .image(let u, _, _) = b { return u } }
        return nil
    }

    /// Author avatars (Gravatar and friends) belong in the header, not the text.
    static func isAvatar(_ b: ContentBlock) -> Bool {
        guard case .image(let url, _, _) = b else { return false }
        let u = url.lowercased()
        return u.contains("gravatar.com/avatar") || u.contains("/avatars/") || u.contains("/avatar/") || u.contains("avatar.")
    }

    static let boilerplate = try! NSRegularExpression(pattern: "^(photo|image|picture|illustration|cover)( by| credit|:)|on (unsplash|pexels|pixabay)\\.?$|^by [^.]{1,50}$|^\\d+ min(ute)?s? read$|^(published|updated|posted)( on| at)? ", options: .caseInsensitive)

    /// The first real sentences of an item for the article list: no credits, bylines, "1 min read"
    /// or "Poetry · Free Verse · Spanish" metadata lines, captions or headings before the text.
    public static func preview(_ html: String, limit: Int = 220) -> String {
        let blocks = article(HTML.blocks(html), title: "")
        var parts: [String] = []
        var length = 0
        for b in blocks {
            guard let t = text(b)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { continue }
            if parts.isEmpty {
                if case .heading = b { continue }
                if case .caption = b { continue }
                let separators = t.components(separatedBy: " · ").count + t.components(separatedBy: " | ").count - 2
                if Readable.matches(boilerplate, t) || Readable.matches(credit, t) || (separators >= 2 && words(t) <= 24) { continue }
            }
            parts.append(t); length += t.count
            if length > limit { break }
        }
        let flat = HTML.collapseWhitespace(parts.joined(separator: " "))
        guard flat.count > limit else { return flat }
        let cut = flat.prefix(limit)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }

    static func text(_ b: ContentBlock) -> String? {
        switch b {
        case .heading(let s, _), .paragraph(let s), .quote(let s), .listItem(let s, _), .caption(let s): return s.plain
        default: return nil
        }
    }

    static func words(_ s: String) -> Int { s.split(whereSeparator: { $0.isWhitespace }).count }

    /// Paragraphs with nothing to read: spaces, a lone bullet or dash, "&nbsp;".
    static func isEmpty(_ b: ContentBlock) -> Bool {
        guard let t = text(b) else { return false }
        return !t.contains { $0.isLetter || $0.isNumber }
    }

    static let widget = try! NSRegularExpression(pattern: "^(share( this)?( on| via)?|share this (article|story|post)|tweet|pin it|email|print|like this|follow (us|me)( on)?|related( posts| articles| stories)?|you (may|might) also like|advertisement|sponsored( content)?|click to share on \\w+|opens in a new window|sign up for (our|the) newsletter|subscribe( to our newsletter)?|\\*? ?subscribers only(\\s+learn more)?|learn more|story text|size width \\* links)[:.!…]?( \\(opens in new window\\))?$", options: .caseInsensitive)

    static func isWidget(_ b: ContentBlock) -> Bool {
        guard let t = text(b)?.trimmingCharacters(in: .whitespacesAndNewlines), words(t) <= 8 else { return false }
        return Readable.matches(widget, t)
    }

    static func dropRepeatedTitle(_ b: [ContentBlock], title: String) -> [ContentBlock] {
        let norm = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let want = norm(title)
        guard !want.isEmpty else { return b }
        var out = b
        for i in out.indices.prefix(3) {
            if case .image = out[i] { continue }
            if let t = text(out[i]), norm(t) == want { out.remove(at: i) }
            break
        }
        return out
    }

    /// "By Adro · Prose Poetry · 1 min read · 105 words · Spanish" (and a following "In Alla Prima")
    /// near the top repeats the header, which already shows author, date and reading time.
    static func dropMetadataLine(_ b: [ContentBlock], author: String?) -> [ContentBlock] {
        var out = b
        for i in out.indices.prefix(4) {
            guard case .paragraph(let p) = out[i] else { continue }
            let t = p.plain.trimmingCharacters(in: .whitespacesAndNewlines)
            let dots = t.components(separatedBy: " · ").count - 1
            let byAuthor = t.lowercased().hasPrefix("by ") || (author.map { !$0.isEmpty && t.contains($0) } ?? false)
            let readTime = t.range(of: "\\d+ ?min(ute)?s? read", options: [.regularExpression, .caseInsensitive]) != nil
            guard words(t) <= 30, (byAuthor && dots >= 1) || (readTime && dots >= 1) else { continue }
            out.remove(at: i)
            if out.indices.contains(i), case .paragraph(let n) = out[i] {
                let nt = n.plain.trimmingCharacters(in: .whitespacesAndNewlines)
                if nt.hasPrefix("In "), words(nt) <= 6, !nt.contains(".") { out.remove(at: i) }
            }
            break
        }
        return out
    }

    static let footer = try! NSRegularExpression(pattern: "^(the post .{1,300} appeared first on .{1,120}|read more|continue reading|keep reading|read (the )?(full|rest of the|entire|original) ?(article|story|post)?( on .{1,60})?|view (the )?(full |original )?(article|story|post)( on .{1,60})?|\\d*\\s*comments?( \\(\\d+\\))?|leave a (comment|reply)|this (entry|post) was posted in .{0,200}|(log|sign) in to (join the conversation|comment|reply).{0,40}|no comments yet.{0,80}|(filed|posted) (under|in) ?.{0,200}|tag(ged|s)?: .{0,200}|[\\d,.]+k? followers?( · [\\d,.]+k? works?)?)[\\s.:…»→›]*$", options: .caseInsensitive)

    /// "The post X appeared first on Y", "Read more", "12 Comments" at the end.
    static func dropFooters(_ b: [ContentBlock]) -> [ContentBlock] {
        var out = b
        while let last = out.last, let t = text(last)?.trimmingCharacters(in: .whitespacesAndNewlines),
              words(t) <= 60, Readable.matches(footer, t) {
            out.removeLast()
        }
        // Site chrome near the end ("Filed under …", "8 followers · 45 works") can sit between
        // other bits of chrome: drop matching short lines among the last few blocks too.
        let tail = max(out.count - 12, 0)
        out = out.enumerated().filter { i, blk in
            guard i >= tail, let t = text(blk)?.trimmingCharacters(in: .whitespacesAndNewlines), words(t) <= 30 else { return true }
            return !Readable.matches(footer, t)
        }.map(\.element)
        return out
    }

    /// The article title is the only h1: page headings start at h2 and never skip a level (max h4).
    static func headings(_ b: [ContentBlock]) -> [ContentBlock] {
        let levels = b.compactMap { if case .heading(_, let l) = $0 { l } else { nil } }
        guard let top = levels.min() else { return b }
        var prev = 1
        return b.map {
            guard case .heading(let s, let l) = $0 else { return $0 }
            var level = l - top + 2
            level = min(level, prev + 1, 4)
            prev = level
            return .heading(s, level: level)
        }
    }

    static let credit = try! NSRegularExpression(pattern: "^(\\(?(photo(graph)?|image|picture|illustration|credit|source|foto|imagen|fotografía|ilustración)s?( by| credit| courtesy of)?\\s*[:/]|©|\\(c\\) )|(credit|photo|image|foto|imagen): [^.]{1,80}\\)?$|getty images\\)?$|/ (reuters|ap|afp|getty|efe)\\)?$|^(photo(graph)?|image|picture|illustration|foto|fotografía|imagen|ilustración) (by|de|por) [^.]{1,80}$| on (unsplash|pexels|pixabay)\\.?$", options: .caseInsensitive)

    /// After a picture: credit lines become the caption, and a paragraph repeating the caption goes.
    static func captions(_ b: [ContentBlock]) -> [ContentBlock] {
        var out: [ContentBlock] = []
        var sinceImage = 1_000
        for blk in b {
            if case .image = blk { out.append(blk); sinceImage = 0; continue }
            sinceImage += 1
            if sinceImage <= 3, case .paragraph(let s) = blk, words(s.plain) <= 40 {
                let t = s.plain.trimmingCharacters(in: .whitespacesAndNewlines)
                if Readable.matches(credit, t) {
                    if case .caption(let c)? = out.last {
                        var merged = c.text; merged.append(AttributedString(" · ")); merged.append(s.text)
                        out[out.count - 1] = .caption(Inline(merged))
                    } else {
                        out.append(.caption(s))
                    }
                    continue
                }
            }
            if sinceImage <= 4, case .caption(let c) = blk {
                // A credit line already made into a caption joins this one; paragraphs between the
                // picture and here that only repeated this caption go.
                var credit: Inline?
                if case .caption(let cr)? = out.last {
                    if cr.plain.contains(c.plain) { continue }          // the credit caption already says it all
                    if !c.plain.contains(cr.plain) { credit = cr; out.removeLast() }
                }
                while case .paragraph(let p)? = out.last, c.plain.hasPrefix(p.plain) || p.plain == c.plain { out.removeLast() }
                if let credit {
                    var merged = c.text; merged.append(AttributedString(" · ")); merged.append(credit.text)
                    out.append(.caption(Inline(merged))); continue
                }
            }
            out.append(blk)
        }
        return out
    }

    static let embedHosts = ["youtube.com", "youtu.be", "vimeo.com", "twitter.com", "x.com", "instagram.com",
                             "tiktok.com", "open.spotify.com", "soundcloud.com", "codepen.io", "bsky.app",
                             "mastodon.social", "podcasts.apple.com", "music.apple.com"]

    static func isEmbedHost(_ url: URL) -> Bool {
        guard let h = url.host?.lowercased() else { return false }
        return embedHosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// A paragraph that is nothing but one link to a video, post or song becomes an embed card.
    static func embed(_ b: ContentBlock) -> ContentBlock {
        guard case .paragraph(let s) = b else { return b }
        let runs = s.text.runs.filter { !String(s.text[$0.range].characters).trimmingCharacters(in: .whitespaces).isEmpty }
        guard let first = runs.first, let url = first.link, runs.allSatisfy({ $0.link == url }), isEmbedHost(url) else { return b }
        return .embed(url: url.absoluteString)
    }
}
