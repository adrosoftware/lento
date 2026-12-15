// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence's on-device model (macOS 26 or later): no key, no account, nothing leaves
/// the Mac. It reads only a few thousand tokens at once, so features send less to it.
public enum AppleAI {
    public enum Status: Equatable, Sendable {
        case ready
        case olderMacOS
        case notEligible
        case turnedOff
        case notReady
        case unavailable(String)

        public var plain: String {
            switch self {
            case .ready: "Ready. Runs on this Mac: free, private, works offline."
            case .olderMacOS: "Needs macOS 26 or later."
            case .notEligible: "This Mac can't run Apple Intelligence."
            case .turnedOff: "Apple Intelligence is turned off. Turn it on in System Settings › Apple Intelligence & Siri."
            case .notReady: "Apple Intelligence is still getting ready (downloading its model). Try again in a while."
            case .unavailable(let why): "Apple Intelligence isn't available: \(why)"
            }
        }
    }

    /// Built with the SDK and running on macOS 26 or later.
    public static var supported: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { return true }
        #endif
        return false
    }

    public static var status: Status {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(.deviceNotEligible): return .notEligible
            case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
            case .unavailable(.modelNotReady): return .notReady
            case .unavailable(let other): return .unavailable(String(describing: other))
            }
        }
        #endif
        return .olderMacOS
    }

    /// How much the model reads at once, in characters (a token is about 4).
    public static var contextCharacters: Int { 4096 * 3 }

    static func provider(_ config: AIConfig) throws -> any AIProvider {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard status == .ready else { throw AIError.plain(status.plain) }
            return AppleProvider(config: config)
        }
        #endif
        throw AIError.plain(Status.olderMacOS.plain)
    }

    /// System Settings › Apple Intelligence & Siri.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!
}

extension AIProvider {
    /// Key points for a model that reads little at once: points for each part of a long article,
    /// then points from those.
    public func summarizeInParts(title: String, text: String, part: Int = 5_000) async throws -> AIResult {
        let p = self
        guard text.count > part else { return try await p.summarize(title: title, text: text) }
        var pieces: [String] = [], rest = Substring(text)
        while !rest.isEmpty, pieces.count < 4 {
            var cut = rest.index(rest.startIndex, offsetBy: min(part, rest.count))
            if cut < rest.endIndex, let space = rest[..<cut].lastIndex(where: { $0 == "\n" || $0 == "." }) { cut = rest.index(after: space) }
            pieces.append(String(rest[..<cut])); rest = rest[cut...]
        }
        var notes: [String] = [], tokensIn = 0, tokensOut = 0, model = ""
        for piece in pieces {
            let r = try await p.summarize(title: title, text: piece)
            notes.append(r.text); tokensIn += r.inputTokens; tokensOut += r.outputTokens; model = r.model
        }
        let r = try await p.summarize(title: title, text: "Notes on the article's parts, in order:\n\n" + notes.joined(separator: "\n\n"))
        return AIResult(text: r.text, inputTokens: tokensIn + r.inputTokens, outputTokens: tokensOut + r.outputTokens, model: model)
    }

}

#if canImport(FoundationModels)
@available(macOS 26, *)
struct AppleProvider: AIProvider {
    let config: AIConfig

    func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
        // A fresh session per request: nothing carries over between requests.
        let session = LanguageModelSession(instructions: system)
        let prompt = messages.map { m in m.role == .user ? m.text : "Earlier answer: \(m.text)" }.joined(separator: "\n\n")
        do {
            let r = try await session.respond(to: prompt, options: GenerationOptions(maximumResponseTokens: min(maxTokens, 1800)))
            let text = r.content
            // Rough counts: the on-device model has no bill, but the usage page counts requests.
            return AIResult(text: text, inputTokens: (system.count + prompt.count) / 4, outputTokens: text.count / 4, model: "Apple on-device")
        } catch let e as LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize: throw AIError.tooLong
            case .guardrailViolation, .refusal: throw AIError.refused
            case .unsupportedLanguageOrLocale: throw AIError.plain("Apple Intelligence doesn't read this language yet.")
            case .assetsUnavailable: throw AIError.plain(AppleAI.Status.notReady.plain)
            case .rateLimited: throw AIError.rateLimited
            default: throw AIError.plain("Apple Intelligence couldn't answer: \(e.localizedDescription)")
            }
        }
    }

    func embed(_ texts: [String]) async throws -> [[Float]] { throw AIError.unsupported("Embeddings") }

    /// Guided generation: the model fills in these types, so the answer is always well formed.
    /// It's turned into the text the plain answers carry, so the rest of Lento reads both alike.
    func guided(_ shape: AIShape, system: String, prompt: String) async throws -> AIResult? {
        do {
            let text: String
            switch shape {
            case .priority:
                let r = try await LanguageModelSession(instructions: system).respond(to: prompt, generating: GuidedRanks.self)
                text = r.content.ranks.map { "\($0.number) | \(min(max($0.score, 0), 100)) | \($0.reason)" }.joined(separator: "\n")
            case .smartRule(let guidedSystem, let names):
                let r = try await LanguageModelSession(instructions: guidedSystem).respond(to: prompt, generating: GuidedFilter.self)
                text = r.content.json(for: prompt, names: names)
            case .keyPoints:
                let r = try await LanguageModelSession(instructions: system).respond(to: prompt, generating: GuidedPoints.self)
                text = r.content.points.map { "- " + $0.trimmingCharacters(in: CharacterSet(charactersIn: "-•*– ")) }.joined(separator: "\n")
            case .brief:
                let r = try await LanguageModelSession(instructions: system).respond(to: prompt, generating: GuidedBrief.self)
                text = r.content.text
            case .digests:
                let r = try await LanguageModelSession(instructions: system).respond(to: prompt, generating: GuidedDigests.self)
                text = r.content.digests.map { "[\($0.number)] \($0.summary)" }.joined(separator: "\n")
            }
            return AIResult(text: text, inputTokens: (system.count + prompt.count) / 4, outputTokens: text.count / 4, model: "Apple on-device")
        } catch let e as LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize: throw AIError.tooLong
            case .guardrailViolation, .refusal: throw AIError.refused
            case .unsupportedLanguageOrLocale: throw AIError.plain("Apple Intelligence doesn't read this language yet.")
            case .assetsUnavailable: throw AIError.plain(AppleAI.Status.notReady.plain)
            case .rateLimited: throw AIError.rateLimited
            default: throw AIError.plain("Apple Intelligence couldn't answer: \(e.localizedDescription)")
            }
        }
    }
}

@available(macOS 26, *)
@Generable
struct GuidedRanks {
    @Guide(description: "One entry for every numbered article")
    var ranks: [GuidedRank]
}

@available(macOS 26, *)
@Generable
struct GuidedRank {
    @Guide(description: "The article's number in the list")
    var number: Int
    @Guide(description: "How much the reader will want it, 0 to 100", .range(0...100))
    var score: Int
    @Guide(description: "Why, in at most 6 words, addressed to the reader, e.g. You read most Swift posts")
    var reason: String
}

@available(macOS 26, *)
@Generable
struct GuidedPoints {
    @Guide(description: "3 to 5 key points, each one short plain sentence in the article's language", .count(3...5))
    var points: [String]
}

@available(macOS 26, *)
@Generable
struct GuidedDigests {
    @Guide(description: "One entry for every numbered article")
    var digests: [GuidedDigest]
}

@available(macOS 26, *)
@Generable
struct GuidedDigest {
    @Guide(description: "The article's number in brackets")
    var number: Int
    @Guide(description: "Two or three plain sentences on what the article says: main point, key facts, names or numbers")
    var summary: String
}

@available(macOS 26, *)
@Generable
struct GuidedBrief {
    @Guide(description: "One sentence: the day so far")
    var headline: String
    @Guide(description: "Three to five sentences on what the day has been about overall")
    var overview: String
    @Guide(description: "The day's main stories, merged with the brief so far, most important first", .count(1...6))
    var themes: [GuidedTheme]
    @Guide(description: "What the new articles add, one or two sentences each; empty for the first brief of the day", .count(0...3))
    var news: [GuidedNews]

    var text: String {
        var lines = ["HEADLINE: \(headline)", "OVERVIEW: \(overview)"]
        for t in themes { lines.append("STORY: \(t.title) | \(t.summary) | \(t.articles.map(String.init).joined(separator: ", "))") }
        for n in news { lines.append("NEW: \(n.line) | \(n.articles.map(String.init).joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }
}

@available(macOS 26, *)
@Generable
struct GuidedTheme {
    @Guide(description: "A few words naming the story's subject, from what the articles are about; never a label like News or Top news")
    var title: String
    @Guide(description: "Two to four plain sentences: what happened or what the articles say, key facts and numbers, why it matters")
    var summary: String
    @Guide(description: "The numbers in brackets of the articles about it")
    var articles: [Int]
}

@available(macOS 26, *)
@Generable
struct GuidedNews {
    @Guide(description: "One or two plain sentences")
    var line: String
    @Guide(description: "The numbers in brackets of the articles it comes from")
    var articles: [Int]
}

/// A Smart Feed in plain parts a small model fills in reliably; turned into the rule JSON.
@available(macOS 26, *)
@Generable
struct GuidedFilter {
    @Guide(description: "A short name for the feed, two or three words")
    var name: String
    @Guide(description: "Topic words or names the article must mention. Several words mean any of them. Empty if the reader names no topic.")
    var words: [String]
    @Guide(description: "Words the reader wants left out, from phrases like but not, except, without. Empty if none.")
    var withoutWords: [String]
    @Guide(description: "Text the title must start with, only if the reader says starts with. Empty otherwise.")
    var titleStartsWith: String
    @Guide(description: "Author name, only if the reader says by someone. Empty otherwise.")
    var author: String
    @Guide(description: "Feed names the reader mentions, exactly as listed. Empty if none.")
    var feeds: [String]
    @Guide(description: "Collection names the reader mentions, exactly as listed. Empty if none.")
    var collections: [String]
    @Guide(description: "Tag names the reader mentions, exactly as listed. Empty if none.")
    var tags: [String]
    @Guide(description: "Only from the last this many days: 1 for today, 7 for this week, 30 for this month. 0 if the reader gives no time.")
    var lastDays: Int
    @Guide(description: "Reading time at least this many minutes, for long reads or over N minutes. 0 otherwise.")
    var atLeastMinutes: Int
    @Guide(description: "Reading time at most this many minutes, for short reads or under N minutes. 0 otherwise.")
    var atMostMinutes: Int
    @Guide(description: "True only if the reader says unread")
    var unreadOnly: Bool
    @Guide(description: "True only if the reader says starred")
    var starredOnly: Bool
    @Guide(description: "True only if the reader says podcasts or audio")
    var audioOnly: Bool
    @Guide(description: "True only if the reader explicitly says capital letters or case matter")
    var caseSensitive: Bool

    /// The rule JSON, keeping only what the reader's own words support: a small model tends to
    /// fill every field, so a word, name or switch the sentence doesn't mention is left out.
    func json(for sentence: String, names: [String] = []) -> String {
        let kinds = names.compactMap { n -> (kind: String, name: String)? in
            guard let colon = n.firstIndex(of: ":") else { return nil }
            return (String(n[..<colon]), String(n[n.index(after: colon)...]))
        }
        let known = Set(kinds.map { $0.name.lowercased() })
        let said = sentence.lowercased()
        let saidWords = Set(said.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        // Capitalized words after the first: the names a reader means ("from Raven Shelf").
        let properWords = Set(sentence.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).dropFirst()
            .filter { $0.first?.isUppercase == true }.map { $0.lowercased() })
        /// The whole phrase, as words, in the sentence.
        func inSentence(_ s: String) -> Bool {
            let w = s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return !w.isEmpty && w.allSatisfy { saidWords.contains($0) }
        }
        func mentioned(_ s: String) -> Bool {
            if inSentence(s) { return true }
            // A feed or collection named by one of its words the reader capitalized ("Raven Shelf" for "Adro on Raven Shelf").
            return s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.count > 2 && properWords.contains(String($0)) }
        }
        func says(_ words: String...) -> Bool { words.contains { said.contains($0) } }
        func clean(_ list: [String]) -> [String] {
            list.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && inSentence($0) }
        }
        /// Names the reader used: the ones written out in full, else the closest one (conditions all
        /// have to hold, so two feeds would match nothing).
        func cleanNames(_ list: [String]) -> [String] {
            let named = list.map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && mentioned($0) && (known.isEmpty || known.contains($0.lowercased())) }
            let full = named.filter(inSentence)
            return full.isEmpty ? Array(named.sorted { $0.count < $1.count }.prefix(1)) : Array(full.prefix(1))
        }
        let caseSensitive = self.caseSensitive && says("case", "capital")
        // These follow the reader's words alone: the model misses or invents them now and then.
        let unreadOnly = saidWords.contains("unread")
        let starredOnly = saidWords.contains("starred")
        let audioOnly = says("podcast", "audio", "episode")
        let lastDays = says("today", "day", "week", "month", "year", "recent", "lately") ? self.lastDays : 0
        let timed = says("minute", "long", "short", "quick", "hour")
        let atLeastMinutes = timed ? self.atLeastMinutes : 0, atMostMinutes = timed ? self.atMostMinutes : 0
        let titleStartsWith = says("start", "begin") ? self.titleStartsWith.trimmingCharacters(in: .whitespaces) : ""
        var author = says("by ", "author", "written") ? self.author.trimmingCharacters(in: .whitespaces) : ""
        if !author.isEmpty, !inSentence(author) {
            // "by Adro" filled in as "Adro Morelos": keep the part the reader wrote.
            author = author.split(separator: " ").filter { saidWords.contains($0.lowercased()) }.joined(separator: " ")
        }
        // A name that only shares the author's name ("by Adro" and the feed "Adro Morelos") isn't asked for.
        func notAuthor(_ list: [String]) -> [String] {
            author.isEmpty ? list : list.filter { !inSentence($0) ? !$0.lowercased().contains(author.lowercased()) : true }
        }
        var feeds = notAuthor(cleanNames(self.feeds)), collections = notAuthor(cleanNames(self.collections)), tags = cleanNames(self.tags)
        // The reader named a feed or collection ("from Raven Shelf") the model took for topic words.
        if feeds.isEmpty, collections.isEmpty, tags.isEmpty, says("from ", " in "),
           let hit = kinds.filter({ inSentence($0.name) }).max(by: { $0.name.count < $1.name.count }) {
            switch hit.kind {
            case "collection": collections = [hit.name]
            case "tag": tags = [hit.name]
            default: feeds = [hit.name]
            }
        }
        // Names, the title's start and switches the reader asked for aren't topic words too.
        let taken = (feeds + collections + tags + [author, titleStartsWith]).map { $0.lowercased() }
        let skip: Set<String> = ["unread", "starred", "podcasts", "podcast", "audio", "articles", "article", "posts", "post", "long", "reads",
                                 "read", "short", "how", "over", "under", "minutes", "minute", "days", "day", "week", "month", "year",
                                 "last", "this", "titles", "title", "start", "starts", "about", "anything", "mentioning", "from", "with",
                                 "by", "the", "and", "or", "not", "but", "word", "words", "poems", "poem"]
        var c: [[String: Any]] = []
        func text(_ field: String, _ op: String, _ value: String) {
            var d: [String: Any] = ["field": field, "op": op, "text": value]
            if caseSensitive { d["matchCase"] = true }
            c.append(d)
        }
        func topical(_ w: String) -> Bool {
            let parts = w.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return !parts.allSatisfy { skip.contains($0) || Int($0) != nil } && !taken.contains { !$0.isEmpty && $0.contains(w.lowercased()) }
        }
        let without = says("not", "except", "without", "exclud", "no ", "leave out") ? clean(withoutWords).filter(topical) : []
        // A phrase with filler in it ("Starred articles about writing") is its topic words.
        func split(_ w: String) -> [String] {
            let parts = w.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return parts.contains { skip.contains($0.lowercased()) } ? parts.filter { !skip.contains($0.lowercased()) } : [w]
        }
        var words = clean(self.words).flatMap(split).filter(topical)
        // The model left the topic out: what follows "about", else a capitalized word the reader used
        // that isn't a name already taken.
        if words.isEmpty, let r = sentence.range(of: #"\b(?:about|mentioning|regarding|on)\s+(.+?)(?=\s+but\b|\s+except\b|\s+without\b|\s+from\b|\s+in the\b|,|\.|$)"#,
                                                 options: [.regularExpression, .caseInsensitive]) {
            let topic = String(sentence[r]).split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
            words = topic.components(separatedBy: CharacterSet(charactersIn: ",")).flatMap { $0.components(separatedBy: " or ") }
                .flatMap { $0.components(separatedBy: " and ") }
                .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^(?:the|a|an)\s+"#, with: "", options: [.regularExpression, .caseInsensitive]) }
                .filter { !$0.isEmpty && topical($0) && !without.contains($0) }
        }
        if words.isEmpty, without.isEmpty {
            words = sentence.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
                .filter { $0.first?.isUppercase == true && !skip.contains($0.lowercased()) && topical($0) }
                .filter { w in !(feeds + collections + tags).contains { $0.lowercased().contains(w.lowercased()) } }
        }
        // Every word the reader leaves out is dropped from the words, if the model listed it there too.
        let keep = words.filter { w in !without.contains { $0.caseInsensitiveCompare(w) == .orderedSame } }
        if !keep.isEmpty { text("anyText", "containsWord", keep.joined(separator: ", ")) }
        for w in without { text("anyText", "notContainsWord", w) }
        if !titleStartsWith.isEmpty, mentioned(titleStartsWith) { text("title", "beginsWith", titleStartsWith) }
        if !author.isEmpty, mentioned(author) { text("author", "contains", author) }
        for f in feeds { c.append(["field": "feed", "op": "is", "name": f]) }
        for f in collections { c.append(["field": "collection", "op": "is", "name": f]) }
        for f in tags { c.append(["field": "tag", "op": "is", "name": f]) }
        if lastDays > 0 { c.append(["field": "published", "op": "inLastDays", "number": lastDays]) }
        if atLeastMinutes > 0 { c.append(["field": "readingTime", "op": "over", "number": atLeastMinutes]) }
        if atMostMinutes > 0 { c.append(["field": "readingTime", "op": "under", "number": atMostMinutes]) }
        if unreadOnly { c.append(["field": "unread", "op": "isTrue"]) }
        if starredOnly { c.append(["field": "starred", "op": "isTrue"]) }
        if audioOnly { c.append(["field": "audio", "op": "isTrue"]) }
        // Several feeds, collections or tags only make sense as "any of them".
        let places = feeds.count + collections.count + tags.count
        var name = self.name.trimmingCharacters(in: .whitespaces)
        let nameWords = name.split(separator: " ").map(String.init)
        if name.isEmpty || name.hasPrefix("Guided") || nameWords.contains(where: { ($0 == "X" || $0 == "Y") && !saidWords.contains($0.lowercased()) }) {
            var head = sentence.split(separator: " ").prefix(4).map(String.init)
            while let last = head.last, head.count > 1, ["but", "and", "or", "not", "from", "with", "the", "by", "in", "of"].contains(last.lowercased()) { head.removeLast() }
            name = head.joined(separator: " ")
        }
        let obj: [String: Any] = ["name": name.isEmpty ? "Smart Feed" : name, "match": places > 1 && c.count == places ? "any" : "all",
                                  "includeRead": !unreadOnly, "conditions": c]
        guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }
}
#endif
