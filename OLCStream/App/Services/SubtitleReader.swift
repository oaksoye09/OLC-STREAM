import AVFoundation
import StreamCore

/// Altyazıyı telefonun sesiyle okur. Uygulamanın ses oturumunu kullanır, telefon sessizdeyken de duyulur.
@MainActor
final class SubtitleReader: NSObject, AVSpeechSynthesizerDelegate {
    static let storageKey = "altyaziSesliOku"

    /// Okuma başlayınca ve bitince haber verir, film o sırada kısılır.
    var speakingChanged: ((Bool) -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    private var voices: [String: AVSpeechSynthesisVoice] = [:]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `seconds`, yazının ekranda kaldığı süredir. Uzun yazı yetişsin diye daha hızlı okunur.
    func read(_ text: String, language: String?, seconds: Double) {
        synthesizer.stopSpeaking(at: .immediate)
        let words = Subtitle.spoken(text)
        guard !words.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = voice(for: language)
        let pace = Double(words.count) / max(seconds, 0.5) / 14
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(max(pace, 1), 1.25))
        speakingChanged?(true)
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speakingChanged?(false)
    }

    /// `language`, "tur" gibi üç harfli koddur. Bilinmiyorsa Türkçe okunur. Telefondaki en iyi ses seçilir.
    private func voice(for language: String?) -> AVSpeechSynthesisVoice? {
        let code = language.flatMap { Locale.LanguageCode($0).identifier(.alpha2) } ?? "tr"
        if let known = voices[code] { return known }
        let best = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == code || $0.language.hasPrefix(code + "-") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        voices[code] = best
        return best
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, !self.synthesizer.isSpeaking else { return }
            speakingChanged?(false)
        }
    }
}
