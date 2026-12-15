// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import AVFoundation
import NaturalLanguage
import ReaderCore

/// Reads the open article aloud with the voices built into macOS. Offline; nothing leaves the Mac.
@MainActor final class Listener: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Listener()
    private let synth = AVSpeechSynthesizer()
    /// Told when speaking starts, pauses or ends, with the article being read (nil when stopped).
    var onChange: ((Int64?, Bool) -> Void)?
    private(set) var articleID: Int64?

    override init() {
        super.init()
        synth.delegate = self
    }

    var isPaused: Bool { synth.isPaused }

    func speak(_ a: Article) {
        stop()
        let text = Self.script(a)
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = Self.voice(for: text)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        u.postUtteranceDelay = 0
        articleID = a.id
        synth.speak(u)
        onChange?(a.id, false)
    }

    func pause() { if synth.pauseSpeaking(at: .word) { onChange?(articleID, true) } }
    func resume() { if synth.continueSpeaking() { onChange?(articleID, false) } }

    func stop() {
        guard articleID != nil || synth.isSpeaking else { return }
        articleID = nil
        synth.stopSpeaking(at: .immediate)
        onChange?(nil, false)
    }

    /// The title, then the text (the full article when Lento has it).
    static func script(_ a: Article) -> String {
        let body = HTML.plainText(a.fullContent ?? a.content)
        return [a.title, body].filter { !$0.isEmpty }.joined(separator: ".\n\n")
    }

    /// A voice in the article's own language, the system's choice for it.
    static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(1000)))
        if let lang = r.dominantLanguage?.rawValue, let v = AVSpeechSynthesisVoice(language: lang) { return v }
        return AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synth.isSpeaking else { return }
            self.articleID = nil
            self.onChange?(nil, false)
        }
    }
}
