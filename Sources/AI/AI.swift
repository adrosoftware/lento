// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Security

// MARK: Protocol

public struct AIMessage: Codable, Hashable, Sendable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var role: Role
    public var text: String
    public init(_ role: Role, _ text: String) { self.role = role; self.text = text }
}

public struct AIResult: Sendable {
    public var text: String
    public var inputTokens: Int
    public var outputTokens: Int
    public var model: String
    public init(text: String, inputTokens: Int, outputTokens: Int, model: String) {
        self.text = text; self.inputTokens = inputTokens; self.outputTokens = outputTokens; self.model = model
    }
}

public enum AIError: Error, CustomStringConvertible, Sendable {
    case notConfigured
    case missingKey
    case unsupported(String)
    case rejectedKey
    case rateLimited
    case usageLimitReached
    case refused
    case http(Int, String)
    case network(String)
    case badResponse
    case outOfRoom
    /// The request is more than the model can read at once (Apple's on-device model).
    case tooLong
    /// A plain-language explanation, shown as is.
    case plain(String)

    public var description: String {
        switch self {
        case .notConfigured: "Connect your AI in Settings › AI to use this."
        case .missingKey: "This provider needs an API key. Add one in Settings › AI."
        case .unsupported(let what): "\(what) isn't available with this provider."
        case .rejectedKey: "The provider rejected the API key. Check it in Settings › AI."
        case .rateLimited: "The provider is rate-limiting requests. Try again in a minute."
        case .usageLimitReached: "You've reached this month's AI limit (Settings › AI)."
        case .refused: "The model declined to answer this one."
        case .http(let code, let msg): msg.isEmpty ? "The provider answered with an error (\(code))." : "Provider error (\(code)): \(msg)"
        case .network(let msg): "Couldn't reach the provider: \(msg)"
        case .badResponse: "The provider's answer couldn't be read."
        case .outOfRoom: "The model ran out of room before answering. Try a faster model in Settings › AI."
        case .tooLong: "That's more than this model can read at once."
        case .plain(let text): text
        }
    }
}

/// Provider-agnostic AI. Adapters implement `chat` (and `embed` where supported);
/// `summarize` and `classify` are built on `chat` but can be overridden.
public protocol AIProvider: Sendable {
    var config: AIConfig { get }
    func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult
    func embed(_ texts: [String]) async throws -> [[Float]]
    func summarize(title: String, text: String) async throws -> AIResult
    func classify(text: String, labels: [String]) async throws -> AIResult
    /// A structured answer, for providers that can be held to a shape (Apple's on-device model):
    /// the same text the plain answer would carry, but always well formed. Nil: not supported.
    func guided(_ shape: AIShape, system: String, prompt: String) async throws -> AIResult?
}

/// The answers some providers can give in a fixed shape.
public enum AIShape: Sendable {
    /// Priority: `number | score | reason` lines.
    case priority
    /// Describe a Smart Feed: the JSON SmartRuleDraft reads. Guided models get their own, shorter
    /// instructions (the names they may use), since the shape replaces the JSON description.
    case smartRule(guidedSystem: String, names: [String])
    /// Key points: `- ` lines.
    case keyPoints
    /// Today so far: the HEADLINE / OVERVIEW / STORY / NEW lines DailyBrief reads.
    case brief
    /// Today so far's article digests: `[id] text` lines.
    case digests
}

public enum AIPrompts {
    public static let summarySystem = """
    You pull the key points out of an article for a busy reader. Reply with 3 to 5 bullet points \
    in the article's language, one per line, each starting with "- ". Each point is one short, \
    plain sentence. No title, no preamble, no closing line, no opinions, nothing that isn't in \
    the article.
    """

    /// The bullet lines of a Key points answer, tolerant of "*", "•", numbering and stray prose.
    public static func keyPoints(_ text: String) -> [String] {
        let lines = AIText.clean(text).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var points: [String] = []
        for l in lines where !l.isEmpty {
            var s = Substring(l)
            if let f = s.first, "-*•–".contains(f) { s = s.dropFirst() }
            else if let dot = s.firstIndex(where: { $0 == "." || $0 == ")" }), s[s.startIndex..<dot].allSatisfy(\.isNumber), dot > s.startIndex {
                s = s[s.index(after: dot)...]
            } else if lines.count > 1 && l.hasSuffix(":") { continue }   // "Key points:" headers
            let p = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            if !p.isEmpty { points.append(p) }
        }
        return Array(points.prefix(6))
    }

    public static func summaryUser(title: String, text: String) -> String {
        "Title: \(title)\n\n\(text)"
    }

    /// Keep requests bounded: roughly the first ~12k words.
    public static func clip(_ text: String, maxCharacters: Int = 60_000) -> String {
        text.count > maxCharacters ? String(text.prefix(maxCharacters)) + " […]" : text
    }
}

extension AIProvider {
    public func guided(_ shape: AIShape, system: String, prompt: String) async throws -> AIResult? { nil }

    /// The structured answer when the provider has one, else the plain answer.
    public func answer(_ shape: AIShape, system: String, prompt: String, maxTokens: Int) async throws -> AIResult {
        if let r = try await guided(shape, system: system, prompt: prompt) { return r }
        return try await chat(system: system, messages: [AIMessage(.user, prompt)], maxTokens: maxTokens)
    }

    public func summarize(title: String, text: String) async throws -> AIResult {
        try await answer(.keyPoints, system: AIPrompts.summarySystem,
                         prompt: AIPrompts.summaryUser(title: title, text: AIPrompts.clip(text)),
                         maxTokens: 4096)   // room for models that think before they answer
    }

    public func classify(text: String, labels: [String]) async throws -> AIResult {
        let system = "Pick the single best label for the text from this list and reply with the label only: \(labels.joined(separator: ", "))"
        return try await chat(system: system, messages: [AIMessage(.user, AIPrompts.clip(text, maxCharacters: 8_000))], maxTokens: 64)
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] { throw AIError.unsupported("Embeddings") }
}

// MARK: Output cleanup

public enum AIText {
    /// Drop the reasoning some local models print before the answer (`<think>…</think>`).
    public static func clean(_ text: String) -> String {
        var t = text
        while let open = t.range(of: "<think>"), let close = t.range(of: "</think>", range: open.upperBound..<t.endIndex) {
            t.removeSubrange(open.lowerBound..<close.upperBound)
        }
        if let close = t.range(of: "</think>") { t = String(t[close.upperBound...]) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: Priority sort

/// Ranks unread articles by how likely this reader is to want them. Only titles, feed names and
/// per-feed open counts are sent (the reader agrees to that once).
public enum AIPriority {
    public struct Candidate: Sendable, Hashable {
        public var id: Int64
        public var title: String
        public var feed: String
        public init(id: Int64, title: String, feed: String) { self.id = id; self.title = title; self.feed = feed }
    }
    public struct Interest: Sendable, Hashable {
        public var feed: String
        public var opened: Int
        public var readRate: Double
        public init(feed: String, opened: Int, readRate: Double) { self.feed = feed; self.opened = opened; self.readRate = readRate }
    }
    public struct Rank: Sendable, Hashable, Codable {
        public var score: Int
        public var reason: String
        public init(score: Int, reason: String) { self.score = score; self.reason = reason }
    }

    public static let system = """
    You sort a reader's unread articles by how much they will want to read each one, using what \
    they read most. For every numbered article reply with one line: number | score from 0 to 100 \
    | a reason of at most 6 words, addressed to the reader, e.g. "You read most Swift posts". \
    One line per article, nothing else.
    """

    public static func prompt(interests: [Interest], recentReads: [String], candidates: [Candidate]) -> String {
        var s = "What this reader opens most (feed: articles opened, share of its posts read):\n"
        for i in interests.prefix(10) { s += "- \(i.feed): \(i.opened), \(Int((i.readRate * 100).rounded()))%\n" }
        if !recentReads.isEmpty {
            s += "\nTitles they read lately:\n"
            for t in recentReads.prefix(8) { s += "- \(t)\n" }
        }
        s += "\nUnread articles:\n"
        for (n, c) in candidates.enumerated() { s += "\(n + 1). [\(c.feed)] \(c.title)\n" }
        return s
    }

    /// Without the bars, as small local models often answer: `3. 82 You read most Swift posts`,
    /// `3: 82 - reason`, `**3** – 82 – reason`.
    static let looseLine = try! NSRegularExpression(pattern: #"^[\s#*\-]*(\d{1,3})[*\s]*[.):\-–—]?\s*(?:score[:\s]*)?(\d{1,3})\b(?:\s*/\s*100)?[\s.:,\-–—]*(.*)$"#, options: .caseInsensitive)

    /// Lines like `3 | 82 | You read most Swift posts`; anything else is skipped.
    public static func parse(_ text: String, candidates: [Candidate]) -> [Int64: Rank] {
        var out: [Int64: Rank] = [:]
        for raw in AIText.clean(text).split(whereSeparator: \.isNewline) {
            let line = String(raw)
            var parts = line.split(separator: "|", maxSplits: 2).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count < 2 {
                let ns = line as NSString
                guard let m = looseLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
                parts = (1...3).map { ns.substring(with: m.range(at: $0)).trimmingCharacters(in: .whitespaces) }
            }
            let num = Int(parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "#.-* ")))
            let score = Int(parts[1].drop(while: { !$0.isNumber }).prefix(while: \.isNumber).prefix(3))
            guard let n = num, let sc = score, n >= 1, n <= candidates.count else { continue }
            var reason = parts.count > 2 ? parts[2].trimmingCharacters(in: CharacterSet(charactersIn: "\"'.* ")) : ""
            if reason.split(separator: " ").count > 8 { reason = reason.split(separator: " ").prefix(8).joined(separator: " ") }
            out[candidates[n - 1].id] = Rank(score: min(max(sc, 0), 100), reason: reason)
        }
        return out
    }
}

// MARK: Configuration

public enum AIProviderKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case apple, anthropic, openai, google, openrouter, ollama, custom
    public var id: String { rawValue }

    /// The kinds this Mac can use: Apple Intelligence only on macOS 26 or later.
    public static var offered: [AIProviderKind] { allCases.filter { $0 != .apple || AppleAI.supported } }

    /// Reads only a few thousand tokens at once: features send less per request.
    public var smallContext: Bool { self == .apple }

    public var label: String {
        switch self {
        case .apple: "Apple Intelligence (on this Mac)"
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .google: "Google"
        case .openrouter: "OpenRouter"
        case .ollama: "Ollama (local)"
        case .custom: "Custom (OpenAI-compatible)"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .apple: "apple:on-device"
        case .anthropic: "https://api.anthropic.com"
        case .openai: "https://api.openai.com/v1"
        case .google: "https://generativelanguage.googleapis.com/v1beta"
        case .openrouter: "https://openrouter.ai/api/v1"
        case .ollama: "http://localhost:11434/v1"
        case .custom: ""
        }
    }

    /// A starting value for the model field; the user can type any model id.
    public var suggestedModel: String {
        switch self {
        case .apple: "Apple on-device model"
        case .anthropic: "claude-opus-5-5"
        case .openai: "gpt-4.1-mini"
        case .google: "gemini-2.5-flash"
        case .openrouter: "anthropic/claude-opus-5-5"
        case .ollama: "llama3.2"
        case .custom: ""
        }
    }

    public var needsKey: Bool { self != .ollama && self != .apple }
    /// Runs on someone else's computer, so choosing it needs the reader's consent first
    /// (Apple Intelligence and Ollama run on this Mac).
    public var hosted: Bool { self != .ollama && self != .apple }
    /// Who receives what is sent, in the consent text.
    public var recipient: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .google: "Google"
        case .openrouter: "OpenRouter, which passes it to the model's provider"
        case .custom: "the server at the address you enter"
        case .apple, .ollama: "this Mac"
        }
    }
    public var editableBaseURL: Bool { self == .custom || self == .ollama }
}

public struct AIConfig: Codable, Hashable, Sendable {
    public var kind: AIProviderKind
    public var model: String
    public var baseURL: String
    public init(kind: AIProviderKind, model: String? = nil, baseURL: String? = nil) {
        self.kind = kind
        self.model = model ?? kind.suggestedModel
        self.baseURL = baseURL ?? kind.defaultBaseURL
    }
}

public enum AIFactory {
    public static func provider(_ config: AIConfig, key: String?) throws -> any AIProvider {
        if config.kind.needsKey && (key ?? "").isEmpty { throw AIError.missingKey }
        if config.baseURL.isEmpty || URL(string: config.baseURL) == nil { throw AIError.notConfigured }
        switch config.kind {
        case .apple: return try AppleAI.provider(config)
        case .anthropic: return AnthropicProvider(config: config, key: key ?? "")
        case .google: return GoogleProvider(config: config, key: key ?? "")
        case .openai, .openrouter, .ollama, .custom: return OpenAICompatibleProvider(config: config, key: key)
        }
    }
}

// MARK: Keychain (keys never touch disk or logs)

public enum AIKeychain {
    static let service = "rocks.adro.lento.ai"

    public static func save(_ key: String, for kind: AIProviderKind) throws {
        delete(kind)
        guard !key.isEmpty else { return }
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw AIError.http(Int(status), "Couldn't save the key to the Keychain") }
    }

    /// The app's earlier working name; keys saved under it move to `service` on first read.
    static let legacyService = "rocks.adro.lector.ai"

    public static func load(_ kind: AIProviderKind) -> String? {
        if let k = read(kind, service: service) { return k }
        guard let old = read(kind, service: legacyService) else { return nil }
        try? save(old, for: kind)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: legacyService,
                       kSecAttrAccount as String: kind.rawValue] as CFDictionary)
        return old
    }

    static func read(_ kind: AIProviderKind, service: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// Every provider key Lento saved, under its current and earlier names.
    public static func deleteAll() {
        for s in [service, legacyService] {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: s] as CFDictionary)
        }
    }

    public static func delete(_ kind: AIProviderKind) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
        ]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: Usage limit

public struct AIUsageLimit: Codable, Hashable, Sendable {
    /// Requests per calendar month; 0 = unlimited.
    public var monthlyRequests: Int = 300
    public init() {}

    public func allows(used: Int) -> Bool { monthlyRequests == 0 || used < monthlyRequests }
}

// MARK: HTTP helper

struct HTTP {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        // Local models on a laptop can take minutes on a long article.
        c.timeoutIntervalForRequest = 300
        return URLSession(configuration: c)
    }()

    static func postJSON(_ url: URL, headers: [String: String], body: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: req) } catch { throw AIError.network(error.localizedDescription) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else {
            switch code {
            case 401, 403: throw AIError.rejectedKey
            case 429: throw AIError.rateLimited
            default:
                let err = json["error"]
                let msg = (err as? [String: Any])?["message"] as? String ?? (err as? String) ?? ""
                throw AIError.http(code, String(msg.prefix(300)))
            }
        }
        return json
    }
}

// MARK: Adapters

/// Anthropic Messages API over raw HTTP (no official Swift SDK).
public struct AnthropicProvider: AIProvider {
    public let config: AIConfig
    let key: String

    public func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
        let url = URL(string: config.baseURL)!.appendingPathComponent("v1/messages")
        var body: [String: Any] = [
            "model": config.model,
            "max_tokens": max(maxTokens, 1024),
            "system": system,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.text] },
        ]
        var headers = ["x-api-key": key, "anthropic-version": "2026-10-21"]
        let m = config.model
        // Summaries are light work: keep effort low on models that take it.
        if ["claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-haiku-5", "claude-opus-4-8", "claude-opus-4-7"].contains(where: m.hasPrefix) {
            body["output_config"] = ["effort": "low"]
        }
        // On a policy decline, let the API retry on a fallback model (models that support it).
        if m.hasPrefix("claude-opus-5") || m.hasPrefix("claude-fable-5") || m == "claude-sonnet-5-5" {
            body["fallbacks"] = "default"
            headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
        }
        let json = try await HTTP.postJSON(url, headers: headers, body: body)
        if json["stop_reason"] as? String == "refusal" { throw AIError.refused }
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw AIError.badResponse }
        let usage = json["usage"] as? [String: Any] ?? [:]
        return AIResult(text: AIText.clean(text),
                        inputTokens: usage["input_tokens"] as? Int ?? 0, outputTokens: usage["output_tokens"] as? Int ?? 0,
                        model: json["model"] as? String ?? config.model)
    }
}

/// OpenAI Chat Completions shape: OpenAI, OpenRouter, Ollama, LM Studio, any compatible server.
public struct OpenAICompatibleProvider: AIProvider {
    public let config: AIConfig
    let key: String?

    var headers: [String: String] {
        var h: [String: String] = [:]
        if let key, !key.isEmpty { h["Authorization"] = "Bearer \(key)" }
        if config.kind == .openrouter { h["X-Title"] = "Lento" }
        return h
    }

    public func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
        let url = URL(string: config.baseURL)!.appendingPathComponent("chat/completions")
        var msgs: [[String: Any]] = [["role": "system", "content": system]]
        msgs += messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        // Local thinking models (qwen3, deepseek-r1…) reason before answering, and Ollama counts
        // that against max_tokens: leave room for it, or the answer comes back empty.
        let budget = config.kind == .ollama ? maxTokens + 4096 : maxTokens
        let json: [String: Any]
        do {
            json = try await HTTP.postJSON(url, headers: headers, body: [
                "model": config.model, "messages": msgs, "max_tokens": budget,
            ])
        } catch let e as AIError where config.kind == .ollama {
            throw Ollama.explain(e, model: config.model)
        }
        let choice = (json["choices"] as? [[String: Any]])?.first
        guard let text = (choice?["message"] as? [String: Any])?["content"] as? String, !AIText.clean(text).isEmpty else {
            throw choice?["finish_reason"] as? String == "length" ? AIError.outOfRoom : AIError.badResponse
        }
        let usage = json["usage"] as? [String: Any] ?? [:]
        return AIResult(text: AIText.clean(text),
                        inputTokens: usage["prompt_tokens"] as? Int ?? 0, outputTokens: usage["completion_tokens"] as? Int ?? 0,
                        model: json["model"] as? String ?? config.model)
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        let url = URL(string: config.baseURL)!.appendingPathComponent("embeddings")
        let json = try await HTTP.postJSON(url, headers: headers, body: ["model": config.model, "input": texts])
        let data = json["data"] as? [[String: Any]] ?? []
        return data.compactMap { ($0["embedding"] as? [Double])?.map(Float.init) }
    }
}

/// The local Ollama server: is it running, and which models does it have.
public enum Ollama {
    public enum Status: Equatable, Sendable {
        case notRunning
        case noModels
        case models([String])
    }

    /// The server's root (the base URL without its OpenAI-compatible `/v1`).
    static func root(_ baseURL: String) -> URL? {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/v1") { s.removeLast(3) }
        return URL(string: s.isEmpty ? "http://localhost:11434" : s)
    }

    public static func status(baseURL: String) async -> Status {
        guard let root = root(baseURL) else { return .notRunning }
        var req = URLRequest(url: root.appendingPathComponent("api/tags"), timeoutInterval: 5)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .notRunning }
        return names(json).isEmpty ? .noModels : .models(names(json))
    }

    /// Installed model names, chat models first (embedding-only models can't answer).
    static func names(_ json: [String: Any]) -> [String] {
        let models = json["models"] as? [[String: Any]] ?? []
        let named = models.compactMap { m -> (String, Bool)? in
            guard let n = m["name"] as? String ?? m["model"] as? String else { return nil }
            let caps = m["capabilities"] as? [String]
            let family = ((m["details"] as? [String: Any])?["family"] as? String ?? "").lowercased()
            let embedOnly = caps.map { !$0.contains("completion") } ?? (family.contains("bert") || n.contains("embed"))
            return (n, embedOnly)
        }
        return named.filter { !$0.1 }.map(\.0).sorted()
    }

    /// Plain-language versions of the errors a local server gives.
    static func explain(_ e: AIError, model: String) -> AIError {
        switch e {
        case .network:
            return .plain("Ollama isn't running. Open the Ollama app, then try again.")
        case .http(404, let msg) where msg.lowercased().contains("not found"):
            return .plain("The model “\(model)” isn't installed in Ollama. Pick an installed one in Settings › AI, or run: ollama pull \(model).")
        default:
            return e
        }
    }
}

/// Google Gemini generateContent.
public struct GoogleProvider: AIProvider {
    public let config: AIConfig
    let key: String

    public func chat(system: String, messages: [AIMessage], maxTokens: Int) async throws -> AIResult {
        let url = URL(string: config.baseURL)!.appendingPathComponent("models/\(config.model):generateContent")
        let json = try await HTTP.postJSON(url, headers: ["x-goog-api-key": key], body: [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": messages.map { ["role": $0.role == .user ? "user" : "model", "parts": [["text": $0.text]]] },
            "generationConfig": ["maxOutputTokens": maxTokens],
        ])
        let cand = (json["candidates"] as? [[String: Any]])?.first
        let parts = ((cand?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw AIError.badResponse }
        let usage = json["usageMetadata"] as? [String: Any] ?? [:]
        return AIResult(text: AIText.clean(text),
                        inputTokens: usage["promptTokenCount"] as? Int ?? 0, outputTokens: usage["candidatesTokenCount"] as? Int ?? 0,
                        model: config.model)
    }
}
