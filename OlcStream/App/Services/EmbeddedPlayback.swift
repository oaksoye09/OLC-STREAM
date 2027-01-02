import AVKit
import StreamCore
import UIKit

/// Yayını açabilecek oynatıcılar, otomatik deneme sırasıyla.
enum PlayerEngine: String, CaseIterable, Identifiable {
    // Ayarlardaki sıra budur. Otomatik de bu sırayla dener, HDR filmde `order` içindeki sırayla.
    case system
    case ksplayer
    case vlc
    case aether
    case mdk
    case mpv

    var id: Self { self }

    var name: String {
        switch self {
        case .system: tr("AVPlayer (Yerel Sistem)")
        case .vlc: "VLC"
        case .ksplayer: "KSPlayer"
        case .mdk: "MDK"
        case .mpv: "mpv"
        case .aether: "AetherEngine (HDR / Atmos)"
        }
    }

    /// Görüntünün üstüne sığan ad.
    var shortName: String {
        switch self {
        case .system: "AVPlayer"
        case .aether: "AetherEngine"
        default: name
        }
    }

    /// Yayını o an açan oynatıcı.
    @MainActor
    static func inUse(_ embedded: (any EmbeddedPlayback)?) -> PlayerEngine {
        switch embedded {
        case is VLCPlayback: .vlc
        case is KSPlayback: .ksplayer
        case is MDKPlayback: .mdk
        case is MPVPlayback: .mpv
        case is AetherPlayback: .aether
        default: .system
        }
    }

    /// Ayarın saklandığı anahtar. Boş değer otomatik demektir.
    static let storageKey = "oynatici"

    /// Derleme işi her oynatıcıyı tek başına dener, yerine başkası geçerse deneme bir şey göstermez.
    private static var isTested: Bool {
        UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[storageKey] != nil
    }

    /// `chosen` boşsa sırayla hepsi denenir. Elle seçilen önce denenir, görüntü vermezse yerine başkası geçer. AVPlayer'ın hiç açamadığı biçimler doğrudan gömülülere gider.
    /// HDR'yi gömülülerden KSPlayer ve AetherEngine olduğu gibi gösterir, `prefersHDR` onları öne alır.
    static func order(chosen: PlayerEngine?, needsEmbedded: Bool, prefersHDR: Bool = false) -> [PlayerEngine] {
        if let chosen {
            let backups = isTested ? [] : [PlayerEngine.system, .ksplayer, .vlc]
            return [chosen] + backups.filter { $0 != chosen && !($0 == .system && needsEmbedded) }
        }
        let order: [PlayerEngine] =
            prefersHDR ? [.system, .ksplayer, .aether, .vlc, .mdk, .mpv] : [.system, .ksplayer, .vlc, .aether, .mdk, .mpv]
        return needsEmbedded ? order.filter { $0 != .system } : order
    }

    /// Yayın televizyondayken geçerli sıra: Chromecast'e yalnızca VLC, AirPlay'e görüntüyü yalnızca AVPlayer gönderir.
    @MainActor
    static func orderForTV(_ order: [PlayerEngine], needsEmbedded: Bool) -> [PlayerEngine] {
        if TVOutput.shared.chosen != nil { return [.vlc] }
        guard TVOutput.shared.isAirPlay, !needsEmbedded else { return order }
        return [.system] + order.filter { $0 != .system }
    }
}

enum EmbeddedPhase: Equatable {
    case opening
    case playing
    case paused
    case ended
    case failed
}

struct EmbeddedTrack: Identifiable, Hashable {
    let id: String
    let name: String
    let isSelected: Bool
}

/// Uygulamaya gömülü oynatıcı. Her yayın için yenisi kurulur, böylece önceki yayının gecikmiş olayları karışmaz.
@MainActor
protocol EmbeddedPlayback: AnyObject {
    var phase: EmbeddedPhase { get }
    /// Saniye olarak. Canlı yayında uzunluk sıfırdır.
    var time: Double { get }
    var length: Double { get }
    /// Görüntünün çizildiği görünüm.
    var view: UIView { get }
    var phaseChanged: ((EmbeddedPhase) -> Void)? { get set }
    var isMuted: Bool { get set }
    /// 1 normal hızdır.
    var speed: Float { get set }
    /// Görüntü gelmeden sıfırdır.
    var videoSize: CGSize { get }
    /// Ekrana en az bir kare geldi mi.
    var hasPicture: Bool { get }
    /// "4K", "HDR10", "Dolby Digital Plus 5.1" gibi, yalnızca oynatıcının bildirdikleri.
    var badges: [String] { get }
    var facts: StreamFacts { get }
    var audioTracks: [EmbeddedTrack] { get }
    var subtitles: [EmbeddedTrack] { get }

    func play()
    func pause()
    /// Sunucudaki bağlantıyı da bırakır. Sonrasında bu nesne yeniden kullanılmaz.
    func stop()
    func seek(to seconds: Double)
    func selectAudio(_ id: String)
    /// `nil` altyazıyı kapatır.
    func selectSubtitle(_ id: String?)
    /// Küçük pencere kullanılabiliyor mu. Görüntü gelmeden `false` olur.
    var canFloat: Bool { get }
    var isFloating: Bool { get }
    func toggleFloating()
    /// Küçük pencereyi açar. Bu oynatıcıda açılamıyorsa `false` döner.
    func float() async -> Bool
    /// Görüntüyü iyileştirebiliyor mu.
    var canEnhance: Bool { get }
    /// Kareleri çipten geçirilebiliyor mu: kare hızı ve çözünürlük yalnızca o zaman artar.
    var boosts: Bool { get }
    func enhance(_ plan: EnhancementPlan)
    /// Kareleri bu kadar saniye önce gösterir.
    func showEarly(_ seconds: Double)
    /// Kareleri okunabiliyor mu. Öyleyse iyileştirme görüntünün üstüne çizilir.
    var sharesFrames: Bool { get }
    /// Ekrandaki karenin kendisi.
    var pixels: CVPixelBuffer? { get }
}

extension EmbeddedPlayback {
    var hasPicture: Bool { videoSize.width > 0 && videoSize.height > 0 }
    var canFloat: Bool { false }
    var isFloating: Bool { false }
    func toggleFloating() {}
    var canEnhance: Bool { false }
    var boosts: Bool { false }
    func enhance(_ plan: EnhancementPlan) {}
    func showEarly(_ seconds: Double) {}
    var sharesFrames: Bool { false }
    var pixels: CVPixelBuffer? { nil }

    /// Kilitliyken ses kapalıysa videoyu durdurur. Kendiliğinden açılan küçük pencereye kısa süre tanınır.
    func pauseInBackground() {
        guard !LiveSettings.playsInBackground, phase == .playing else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !isFloating, UIApplication.shared.applicationState == .background else { return }
            pause()
        }
    }

    /// Küçük pencere düğmesi gösterilsin mi. Kendi penceresi olmayan oynatıcıda yayın KSPlayer'a geçer.
    var offersFloating: Bool {
        canFloat || (phase == .playing && AVPictureInPictureController.isPictureInPictureSupported())
    }

    func float() async -> Bool {
        guard canFloat else { return false }
        toggleFloating()
        for _ in 0..<25 {
            if isFloating { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return isFloating
    }
}

extension PlayerEngine {
    /// AVPlayer için `nil`. `opensFast` küçük tamponla başlar, canlı yayında geçişi kısaltır.
    /// `buffer` kullanıcının seçtiği tampondur, sıfırsa oynatıcının kendi değeri kullanılır.
    /// `sendsToTV` verilirse VLC, seçilen Chromecast'e gönderir.
    @MainActor
    func makeEmbedded(url: URL, opensFast: Bool = false, buffer: Int = 0, sendsToTV: Bool = false) -> (any EmbeddedPlayback)? {
        switch self {
        case .system: nil
        case .vlc:
            VLCPlayback(url: url, opensFast: opensFast, buffer: buffer, renderer: sendsToTV ? TVOutput.shared.chosen : nil)
        case .ksplayer: KSPlayback(url: url, opensFast: opensFast, buffer: buffer)
        case .mdk: MDKPlayback(url: url, opensFast: opensFast, buffer: buffer)
        case .mpv: MPVPlayback(url: url, opensFast: opensFast, buffer: buffer)
        case .aether: AetherPlayback(url: url)
        }
    }
}
