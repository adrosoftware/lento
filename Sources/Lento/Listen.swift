// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AppKit
import AVFoundation
import NaturalLanguage
import ReaderCore

/// Reads the open article aloud with the voices built into macOS, paragraph by paragraph, with the
/// best voice installed for the article's language. Offline; nothing leaves the Mac.
@MainActor final class Listener: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Listener()
    private let synth = AVSpeechSynthesizer()
    /// Told when speaking starts, pauses or ends, with the article being read (nil when stopped).
    var onChange: ((Int64?, Bool) -> Void)?
    /// Told which block is being read (nil for the title, and when reading stops).
    var onBlock: ((ContentBlock?) -> Void)?
    private(set) var articleID: Int64?
    /// The language of the article being read ("en"), for the quick voice menu.
    private(set) var language: String?
    /// What is being read, and which part is speaking, so a new voice or speed can pick up there.
    private var parts: [SpeechScript.Part] = []
    private var current = 0
    /// Utterances in the order they were queued, each with its index in `parts`.
    private var queued: [(AVSpeechUtterance, Int)] = []

    override init() {
        super.init()
        synth.delegate = self
    }

    var isPaused: Bool { synth.isPaused }

    /// Starts reading; returns the voice it reads with.
    @discardableResult
    func speak(_ a: Article, blocks: [ContentBlock], voices: [String: String], rate: Double) -> AVSpeechSynthesisVoice? {
        stop()
        parts = SpeechScript.parts(title: a.title, blocks: blocks)
        guard !parts.isEmpty else { return nil }
        let lang = Voices.language(of: parts.prefix(12).map(\.text).joined(separator: " "))
        language = lang
        articleID = a.id
        let voice = queue(from: 0, voice: Voices.voice(for: lang, chosen: voices), rate: rate)
        onChange?(a.id, false)
        return voice
    }

    /// A new voice or speed while reading: start the paragraph being read again with it.
    func retune(voices: [String: String], rate: Double) {
        guard articleID != nil, let lang = language, !parts.isEmpty else { return }
        let from = current
        queued = []                              // so the cancelled utterances report nothing
        synth.stopSpeaking(at: .immediate)
        queue(from: from, voice: Voices.voice(for: lang, chosen: voices), rate: rate)
        onChange?(articleID, false)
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

    /// A sentence in the voice, for Settings.
    func preview(_ voice: AVSpeechSynthesisVoice, rate: Double) {
        stop()
        let u = AVSpeechUtterance(string: Voices.sample(for: voice.language))
        u.voice = voice
        u.rate = Float(rate)
        synth.speak(u)
    }

    func pause() { if synth.pauseSpeaking(at: .word) { onChange?(articleID, true) } }
    func resume() { if synth.continueSpeaking() { onChange?(articleID, false) } }

    func stop() {
        let wasReading = articleID != nil
        articleID = nil
        queued = []
        parts = []
        language = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if wasReading { onChange?(nil, false); onBlock?(nil) }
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
            self.articleID = nil
            self.queued = []
            self.parts = []
            self.onChange?(nil, false)
            self.onBlock?(nil)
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
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { base($0.language) == lang && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                let ar = a.language.hasSuffix(region), br = b.language.hasSuffix(region)
                if ar != br { return ar }
                if (a.identifier == systemDefault) != (b.identifier == systemDefault) { return a.identifier == systemDefault }
                return a.name < b.name
            }
    }

    static func best(for lang: String) -> AVSpeechSynthesisVoice? { all(for: lang).first }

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
