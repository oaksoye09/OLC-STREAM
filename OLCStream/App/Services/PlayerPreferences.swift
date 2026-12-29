import AVFoundation
import Observation
import StreamCore
import UIKit

/// Film ve yayınlarda birden fazla ses varsa kendiliğinden seçilecek dil.
enum AudioLanguage: String, CaseIterable, Identifiable {
    case original = ""
    case turkish = "tr"
    case english = "en"
    case german = "de"

    static let storageKey = "sesDili"

    var id: Self { self }

    var name: String {
        switch self {
        case .original: "Yayının kendi seçimi"
        case .turkish: "Türkçe"
        case .english: "İngilizce"
        case .german: "Almanca"
        }
    }

    static var current: Self {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init) ?? .original
    }

    /// Dosyalarda dilin yazılma biçimleri.
    private var words: Set<String> {
        switch self {
        case .original: []
        case .turkish: ["tr", "tur", "turkish", "turkce", "turk", "dublaj"]
        case .english: ["en", "eng", "english", "ingilizce"]
        case .german: ["de", "ger", "deu", "german", "deutsch", "almanca"]
        }
    }

    @MainActor
    static func apply(to playback: any EmbeddedPlayback) {
        let words = current.words
        let tracks = playback.audioTracks
        guard !words.isEmpty, tracks.count > 1 else { return }
        let match = tracks.first { !words.isDisjoint(with: $0.name.searchKey.split { !$0.isLetter }.map(String.init)) }
        if let match, !match.isSelected { playback.selectAudio(match.id) }
    }

    @MainActor
    static func apply(to player: AVPlayer) {
        let criteria = current == .original
            ? nil : AVPlayerMediaSelectionCriteria(preferredLanguages: [current.rawValue], preferredMediaCharacteristics: nil)
        player.setMediaSelectionCriteria(criteria, forMediaCharacteristic: .audible)
    }
}

/// Bazı hesaplar yalnızca belirli bir uygulama adıyla gelen istekleri kabul eder.
enum StreamIdentity {
    static let storageKey = "ozelUserAgent"

    static var userAgent: String? {
        let text = UserDefaults.standard.string(forKey: storageKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    static func item(url: URL) -> AVPlayerItem {
        guard let userAgent else { return AVPlayerItem(url: url) }
        return AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: userAgent]))
    }
}

/// Ayar açıksa oynatıcıyı yatay başlatır, ekrandan çıkılınca telefonu dik konuma döndürür.
@MainActor
final class LandscapeStart {
    static let storageKey = "yatayBaslat"
    private var hasRotated = false

    func begin() {
        guard !hasRotated, UserDefaults.standard.bool(forKey: Self.storageKey) else { return }
        hasRotated = true
        LivePlayerView.rotate(to: .landscape)
    }

    deinit {
        guard hasRotated else { return }
        Task { @MainActor in LivePlayerView.rotate(to: .portrait) }
    }
}

/// Ekranda açık oynatıcı sayısı. İzlerken üstüne pencere açılmaz, sekme çubuğu gizlenir.
@MainActor
@Observable
final class PlayerPresence {
    static let shared = PlayerPresence()
    var openPlayers = 0
    /// Bunların başlığı ortak hava satırının altında kalır: satır sayfa açılırken kalkarsa üst tuşlar saatin üstüne kayar.
    var pagesWithRow = 0

    var hidesWeatherRow: Bool { openPlayers > pagesWithRow }
}
