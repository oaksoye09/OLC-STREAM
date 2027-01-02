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
    case french = "fr"
    case spanish = "es"
    case italian = "it"
    case russian = "ru"
    case arabic = "ar"
    /// Yalnızca canlı TV'de: oynatıcıdan en son elle seçilen dil.
    case last = "son"

    static let storageKey = "sesDili"
    static let liveKey = "canliSesDili"
    private static let seriesKey = "diziSesleri"

    var id: Self { self }

    var name: String {
        switch self {
        case .original: tr("Yayının kendi seçimi")
        case .turkish: tr("Türkçe")
        case .english: tr("İngilizce")
        case .german: tr("Almanca")
        case .french: tr("Fransızca")
        case .spanish: tr("İspanyolca")
        case .italian: tr("İtalyanca")
        case .russian: tr("Rusça")
        case .arabic: tr("Arapça")
        case .last: tr("Otomatik (son seçtiğim)")
        }
    }

    /// Film ve dizide seçilebilenler.
    static let choices = allCases.filter { $0 != .last }
    static let liveChoices: [Self] = [.last] + choices
    /// Altyazıda da kullanılan gerçek diller.
    static let languages = choices.filter { $0 != .original }

    static var current: Self {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init) ?? .original
    }

    /// Canlı TV'nin dili. Oynatıcıdan hiç seçilmediyse film ve dizininki geçerlidir.
    static var live: Self {
        let chosen = UserDefaults.standard.string(forKey: liveKey).flatMap(Self.init) ?? .last
        guard chosen == .last else { return chosen }
        return UserDefaults.standard.string(forKey: LiveTracks.lastAudioKey).flatMap(Self.init) ?? current
    }

    /// Ses veya altyazının adından dili.
    static func guess(from name: String) -> Self? { languages.first { $0.matches(name) } }

    func matches(_ name: String) -> Bool {
        !words.isDisjoint(with: name.searchKey.split { !$0.isLetter }.map(String.init))
    }

    // MARK: - Dizinin kendi sesi

    private static var chosen: [String: String] {
        UserDefaults.standard.dictionary(forKey: seriesKey) as? [String: String] ?? [:]
    }

    /// Dizide elle seçilen ses sonraki bölümlerde de seçilir.
    static func remember(_ track: String, for item: MediaItem?) {
        guard let item, item.kind == .series else { return }
        var all = chosen
        all[item.id] = track
        UserDefaults.standard.set(all, forKey: seriesKey)
    }

    /// Dosyalarda dilin yazılma biçimleri.
    private var words: Set<String> {
        switch self {
        case .original, .last: []
        case .turkish: ["tr", "tur", "turkish", "turkce", "turk", "dublaj"]
        case .english: ["en", "eng", "english", "ingilizce"]
        case .german: ["de", "ger", "deu", "german", "deutsch", "almanca"]
        case .french: ["fr", "fre", "fra", "french", "francais", "fransizca"]
        case .spanish: ["es", "spa", "spanish", "espanol", "ispanyolca"]
        case .italian: ["it", "ita", "italian", "italiano", "italyanca"]
        case .russian: ["ru", "rus", "russian", "rusca"]
        case .arabic: ["ar", "ara", "arabic", "arapca"]
        }
    }

    @MainActor
    static func apply(_ language: Self, to playback: any EmbeddedPlayback, item: MediaItem? = nil) {
        let tracks = playback.audioTracks
        if let item, let name = chosen[item.id], let own = tracks.first(where: { $0.name == name }) {
            if !own.isSelected { playback.selectAudio(own.id) }
            return
        }
        guard !language.words.isEmpty, tracks.count > 1 else { return }
        let match = tracks.first { language.matches($0.name) }
        if let match, !match.isSelected { playback.selectAudio(match.id) }
    }

    @MainActor
    static func apply(_ language: Self, to player: AVPlayer) {
        let criteria = language == .original
            ? nil : AVPlayerMediaSelectionCriteria(preferredLanguages: [language.rawValue], preferredMediaCharacteristics: nil)
        player.setMediaSelectionCriteria(criteria, forMediaCharacteristic: .audible)
    }
}

/// Bazı hesaplar yalnızca belirli bir uygulama adıyla gelen istekleri kabul eder.
enum StreamIdentity {
    static let storageKey = "ozelUserAgent"

    /// Sunucu adına göre, yalnızca o hesaba gönderilen adlar.
    static let accountsKey = "hesapKimlikleri"

    private static var own: [String: String] {
        UserDefaults.standard.dictionary(forKey: accountsKey) as? [String: String] ?? [:]
    }

    static func ownAgent(for url: URL) -> String? { url.host.flatMap { own[$0] } }

    static func setOwnAgent(_ text: String, for server: URL) {
        guard let host = server.host else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = own
        all[host] = text.isEmpty ? nil : text
        UserDefaults.standard.set(all, forKey: accountsKey)
    }

    static func userAgent(for url: URL) -> String? { ownAgent(for: url) ?? userAgent }

    private static var userAgent: String? {
        let text = UserDefaults.standard.string(forKey: storageKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    static func item(url: URL) -> AVPlayerItem {
        guard let userAgent = userAgent(for: url) else { return AVPlayerItem(url: url) }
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
