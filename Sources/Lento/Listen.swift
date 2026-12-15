// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import AVFoundation
import NaturalLanguage
import ReaderCore

/// Reads the open article aloud, paragraph by paragraph, offline. Two engines:
/// - the Mac's own system voice (what `say` and Spoken Content use, Siri voices included), read
///   through NSSpeechSynthesizer, the only way an app can reach a Siri voice;
/// - a specific installed voice (Premium, Enhanced or basic) through AVSpeechSynthesizer.
@MainActor final class Listener: NSObject, AVSpeechSynthesizerDelegate, NSSpeechSynthesizerDelegate {
    static let shared = Listener()
    private let synth = AVSpeechSynthesizer()
    /// Created off the main thread (it takes most of a second to load the voice); see `prepare()`.
    private var systemSynth: NSSpeechSynthesizer?
    private var systemRate: Float = 180
    private var system: NSSpeechSynthesizer {
        if let s = systemSynth { return s }
        adopt(NSSpeechSynthesizer())
        return systemSynth!
    }
    /// Told when speaking starts, pauses or ends, with the article being read (nil when stopped).
    var onChange: ((Int64?, Bool) -> Void)?
    /// Told which block is being read, by position (nil for the title, and when reading stops).
    var onBlock: ((Int?) -> Void)?
    private(set) var articleID: Int64?
    /// The language of the article being read ("en"), for the quick voice menu.
    private(set) var language: String?
    /// What is being read, and which part is speaking, so a new voice or speed can pick up there.
    private var parts: [SpeechScript.Part] = []
    private var current = 0
    /// Utterances in the order they were queued, each with its index in `parts`.
    private var queued: [(AVSpeechUtterance, Int)] = []
    /// System voice: the part being spoken, a run counter that cancels stale callbacks, and pause.
    private var usingSystem = false
    private var run = 0
    private var systemPaused = false
    private var gap: Task<Void, Never>?

    override init() {
        super.init()
        synth.delegate = self
    }

    private func adopt(_ s: NSSpeechSynthesizer) {
        guard systemSynth == nil else { return }
        systemRate = s.rate > 0 ? s.rate : 180
        s.delegate = self
        systemSynth = s
    }

    /// Loads the system voice in the background, so the first Listen doesn't freeze the window.
    func prepare() {
        guard systemSynth == nil else { return }
        Task.detached(priority: .utility) {
            nonisolated(unsafe) let s = NSSpeechSynthesizer()
            await MainActor.run { Listener.shared.adopt(s) }
        }
    }

    var isPaused: Bool { usingSystem ? systemPaused : synth.isPaused }

    /// Starts reading; returns the installed voice it reads with (nil for the system voice).
    @discardableResult
    func speak(_ a: Article, blocks: [ContentBlock], voices: [String: String], rate: Double) -> AVSpeechSynthesisVoice? {
        stop()
        parts = SpeechScript.parts(title: a.title, blocks: blocks)
        guard !parts.isEmpty else { return nil }
        let lang = Voices.language(of: parts.prefix(12).map(\.text).joined(separator: " "))
        language = lang
        articleID = a.id
        let voice = start(from: 0, voices: voices, rate: rate)
        onChange?(a.id, false)
        return voice
    }

    /// A new voice or speed while reading: start the paragraph being read again with it.
    func retune(voices: [String: String], rate: Double) {
        guard articleID != nil, !parts.isEmpty else { return }
        let from = current
        halt()
        start(from: from, voices: voices, rate: rate)
        onChange?(articleID, false)
    }

    @discardableResult
    private func start(from i: Int, voices: [String: String], rate: Double) -> AVSpeechSynthesisVoice? {
        let lang = language ?? "en"
        if Voices.usesSystem(lang, chosen: voices) {
            usingSystem = true
            system.rate = systemRate * Float(rate / 0.5)
            current = i
            speakSystem(i, first: true)
            return nil
        }
        usingSystem = false
        return queue(from: i, voice: Voices.voice(for: lang, chosen: voices), rate: rate)
    }

    @discardableResult
    private func queue(from start: Int, voice: AVSpeechSynthesisVoice?, rate: Double) -> AVSpeechSynthesisVoice? {
        current = start
        queued = parts.indices.dropFirst(start).map { i in
            let p = parts[i]
            let u = AVSpeechUtterance(string: p.text)
            u.voice = voice
            u.rate = Float(rate)
            u.preUtteranceDelay = i == start ? 0 : p.before
            u.postUtteranceDelay = p.after
            return (u, i)
        }
        for (u, _) in queued { synth.speak(u) }
        return voice
    }

    private func speakSystem(_ i: Int, first: Bool = false) {
        guard parts.indices.contains(i) else { finish(); return }
        run += 1
        let mine = run
        let delay = first ? 0 : parts[i].before + (i > 0 ? parts[i - 1].after : 0)
        gap = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, !Task.isCancelled, mine == self.run, self.articleID != nil || self.previewing else { return }
            self.current = i
            self.onBlock?(self.parts[i].block)
            self.system.startSpeaking(self.parts[i].text)
        }
    }

    private var previewing = false

    /// A sentence in the voice, for Settings; nil means the system voice.
    func preview(_ voice: AVSpeechSynthesisVoice?, rate: Double, language: String) {
        stop()
        let text = Voices.sample(for: voice?.language ?? language)
        if let voice {
            let u = AVSpeechUtterance(string: text)
            u.voice = voice
            u.rate = Float(rate)
            synth.speak(u)
        } else {
            previewing = true
            system.rate = systemRate * Float(rate / 0.5)
            system.startSpeaking(text)
        }
    }

    func pause() {
        if usingSystem {
            system.pauseSpeaking(at: .wordBoundary); systemPaused = true; onChange?(articleID, true)
        } else if synth.pauseSpeaking(at: .word) { onChange?(articleID, true) }
    }

    func resume() {
        if usingSystem {
            system.continueSpeaking(); systemPaused = false; onChange?(articleID, false)
        } else if synth.continueSpeaking() { onChange?(articleID, false) }
    }

    /// Silences both engines without forgetting the article.
    private func halt() {
        run += 1
        gap?.cancel()
        queued = []                              // so the cancelled utterances report nothing
        systemPaused = false
        previewing = false
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if let s = systemSynth, s.isSpeaking { s.stopSpeaking() }
    }

    func stop() {
        let wasReading = articleID != nil
        articleID = nil
        halt()
        parts = []
        language = nil
        usingSystem = false
        if wasReading { onChange?(nil, false); onBlock?(nil) }
    }

    private func finish() {
        articleID = nil
        queued = []
        parts = []
        usingSystem = false
        onChange?(nil, false)
        onBlock?(nil)
    }

    nonisolated func speechSynthesizer(_ s: NSSpeechSynthesizer, didFinishSpeaking finished: Bool) {
        Task { @MainActor in
            if self.previewing { self.previewing = false; return }
            guard finished, self.usingSystem, self.articleID != nil else { return }
            self.speakSystem(self.current + 1)
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in
            guard let hit = self.queued.first(where: { ObjectIdentifier($0.0) == id }) else { return }
            self.current = hit.1
            self.onBlock?(self.parts.indices.contains(hit.1) ? self.parts[hit.1].block : nil)
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in
            // Done when the last queued part ends (or a preview ends while nothing is queued).
            guard let last = self.queued.last, ObjectIdentifier(last.0) == id else { return }
            self.finish()
        }
    }
}

/// Which voice reads what. Apple keeps Siri's own voices to itself; the most natural ones apps can
/// use are the Premium and Enhanced voices people download in System Settings.
enum Voices {
    /// The article's language as a base code ("en", "es"), falling back to the Mac's.
    static func language(of text: String) -> String {
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(2000)))
        if let l = r.dominantLanguage?.rawValue { return base(l) }
        return base(Locale.preferredLanguages.first ?? "en")
    }

    static func base(_ code: String) -> String {
        String(code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? Substring(code)).lowercased()
    }

    /// Every usable voice for a language, best first: Premium, then Enhanced, then the rest; the
    /// reader's own region before others; novelty voices (Bells, Zarvox…) never.
    static func all(for lang: String) -> [AVSpeechSynthesisVoice] {
        let region = Locale.current.region?.identifier ?? ""
        let systemDefault = AVSpeechSynthesisVoice(language: lang)?.identifier
        return installed
            .filter { base($0.language) == lang && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                let ar = a.language.hasSuffix(region), br = b.language.hasSuffix(region)
                if ar != br { return ar }
                if (a.identifier == systemDefault) != (b.identifier == systemDefault) { return a.identifier == systemDefault }
                return a.name < b.name
            }
    }

    /// The installed voices. Asking macOS for them takes a moment, so it's asked once and again
    /// whenever Lento comes back to the front (a voice may have been downloaded meanwhile).
    nonisolated(unsafe) private static var cache: [AVSpeechSynthesisVoice]?
    static var installed: [AVSpeechSynthesisVoice] {
        if let c = cache { return c }
        let v = AVSpeechSynthesisVoice.speechVoices()
        cache = v
        return v
    }
    /// Fetches the list off the main thread, so neither launch nor Listen waits for it.
    static func refresh() {
        Task.detached(priority: .utility) {
            nonisolated(unsafe) let v = AVSpeechSynthesisVoice.speechVoices()
            await MainActor.run { cache = v }
        }
    }

    static func best(for lang: String) -> AVSpeechSynthesisVoice? { all(for: lang).first }

    /// Stands for the Mac's own system voice in the per-language choice.
    static let systemID = "system"

    /// The Mac's language, which the system voice speaks.
    static var systemLanguage: String { base(Locale.preferredLanguages.first ?? "en") }

    /// Read with the system voice: when chosen, or by default for the Mac's own language when no
    /// Premium or Enhanced voice is installed for it (the system voice may be a Siri voice, which
    /// apps can't pick any other way).
    static func usesSystem(_ lang: String, chosen: [String: String]) -> Bool {
        guard lang == systemLanguage else { return false }
        if let id = chosen[lang] { return id == systemID }
        return !hasNatural(lang)
    }

    /// The reader's choice for the language if it is still installed, otherwise the best one.
    static func voice(for lang: String, chosen: [String: String]) -> AVSpeechSynthesisVoice? {
        if let id = chosen[lang], let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return best(for: lang) ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
    }

    /// Languages worth a row in Settings: the Mac's preferred ones that have voices.
    static func settingsLanguages() -> [String] {
        var seen: [String] = []
        for l in Locale.preferredLanguages.map(base) where !seen.contains(l) && !all(for: l).isEmpty { seen.append(l) }
        if seen.isEmpty { seen = ["en"] }
        return Array(seen.prefix(4))
    }

    static func hasNatural(_ lang: String) -> Bool { all(for: lang).contains { $0.quality != .default } }

    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String? {
        switch v.quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: nil
        }
    }

    static func languageName(_ lang: String) -> String {
        Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang
    }

    static func regionName(_ v: AVSpeechSynthesisVoice) -> String? {
        let parts = v.language.split(separator: "-")
        guard parts.count > 1 else { return nil }
        return Locale.current.localizedString(forRegionCode: String(parts[1]))
    }

    static func sample(for language: String) -> String {
        switch base(language) {
        case "es": "Hola. Así sonará Lento cuando te lea un artículo."
        case "fr": "Bonjour. Voici comment Lento vous lira un article."
        case "de": "Hallo. So klingt Lento, wenn es dir einen Artikel vorliest."
        case "it": "Ciao. Ecco come Lento ti leggerà un articolo."
        case "pt": "Olá. É assim que o Lento vai ler um artigo para você."
        default: "Hello. This is how Lento will sound when it reads you an article."
        }
    }

    /// Where voices are downloaded: Accessibility › Read & Speak on macOS 26, Spoken Content before.
    @MainActor static func openVoiceSettings() {
        let urls = ["x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent",
                    "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent"]
        for s in urls { if let u = URL(string: s), NSWorkspace.shared.open(u) { return } }
    }

    /// The clicks from that page to the download list, for this version of macOS.
    static var downloadSteps: String {
        if ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)) {
            return "In Read & Speak, click ⓘ next to System voice, then Voice. Search “Premium” and click the cloud next to Ava, Zoe or another voice."
        }
        return "In Spoken Content, open the System voice menu and choose Manage Voices… Tick Ava (Premium), Zoe (Premium) or another voice."
    }

    /// Installed voices for a language, by quality.
    static func grouped(_ lang: String) -> [(title: String, voices: [AVSpeechSynthesisVoice])] {
        let all = all(for: lang)
        return [("Premium", all.filter { $0.quality == .premium }),
                ("Enhanced", all.filter { $0.quality == .enhanced }),
                ("Basic", all.filter { $0.quality == .default })].filter { !$0.voices.isEmpty }
    }

    static func hasPremium(_ lang: String) -> Bool { all(for: lang).contains { $0.quality == .premium } }
}
