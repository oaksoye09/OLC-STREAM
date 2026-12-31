import StreamCore
import SwiftUI

/// Olc Enhance'in renk seçenekleri.
enum EnhancementColor: String, CaseIterable, Identifiable {
    case off
    case natural
    case dynamic
    case cinema

    var id: Self { self }

    var name: String {
        switch self {
        case .off: "Kapalı"
        case .natural: "Doğal"
        case .dynamic: "Dinamik"
        case .cinema: "Sinema"
        }
    }

    /// Değişmeyen görüntüye eklenen paylar.
    var contrast: Float { [.natural: 0.05, .dynamic: 0.08, .cinema: 0.06][self] ?? 0 }
    var saturation: Float { [.natural: 0.15, .dynamic: 0.28, .cinema: -0.05][self] ?? 0 }
}

/// Olc Enhance'in gücü: netliğin ve rengin ne kadar değişeceği.
enum EnhancementStrength: String, CaseIterable, Identifiable {
    case light
    case clear
    case strong
    case maximum

    static let storageKey = "canliIyilestirmeGucu"

    var id: Self { self }

    var name: String {
        switch self {
        case .light: "Hafif"
        case .clear: "Belirgin"
        case .strong: "Güçlü"
        case .maximum: "Maksimum"
        }
    }

    var factor: Float {
        switch self {
        case .light: 0.5
        case .clear: 1
        case .strong: 1.6
        case .maximum: 2.2
        }
    }
}

/// Olc Enhance'te seçilenler.
struct EnhancementPlan: Equatable {
    /// 25 karelik yayını 50 kareye çıkarır.
    var addsFrames = false
    /// Düşük çözünürlüklü görüntüyü büyütür.
    var enlarges = false
    var color = EnhancementColor.off
    var sharpens = false
    var strength = EnhancementStrength.clear

    var isOn: Bool { addsFrames || enlarges || color != .off || sharpens }
    /// Karelerin telefonun yapay zekâ çipinden geçmesi gerekiyor mu.
    var needsModels: Bool { addsFrames || enlarges }

    static let framesKey = "iyilestirmeKareHizi"
    static let sizeKey = "iyilestirmeCozunurluk"
    static let colorKey = "iyilestirmeRenk"
    static let sharpnessKey = "iyilestirmeKeskinlik"
    static let keys = [framesKey, sizeKey, colorKey, sharpnessKey, EnhancementStrength.storageKey]

    /// Tek düğmeli eski sürümde açık bırakıldıysa hepsi açık başlar, eski modun rengi seçilir.
    static let atFirst: EnhancementPlan = {
        let stored = UserDefaults.standard
        let wasOn = stored.object(forKey: "canliIyilestirme") as? Bool ?? stored.bool(forKey: "goruntuIyilestirme")
        guard wasOn else { return EnhancementPlan() }
        let mode = stored.string(forKey: "canliIyilestirmeModu")
        return EnhancementPlan(
            addsFrames: mode != "cinema", enlarges: true,
            color: mode == "sport" ? .dynamic : mode == "cinema" ? .cinema : .natural, sharpens: true)
    }()

    /// Görünüm dışında okumak için.
    static var current: EnhancementPlan {
        let stored = UserDefaults.standard
        return EnhancementPlan(
            addsFrames: stored.object(forKey: framesKey) as? Bool ?? atFirst.addsFrames,
            enlarges: stored.object(forKey: sizeKey) as? Bool ?? atFirst.enlarges,
            color: stored.string(forKey: colorKey).flatMap(EnhancementColor.init) ?? atFirst.color,
            sharpens: stored.object(forKey: sharpnessKey) as? Bool ?? atFirst.sharpens,
            strength: stored.string(forKey: EnhancementStrength.storageKey).flatMap(EnhancementStrength.init) ?? .clear)
    }
}

/// Seçilenleri okuyup saklar, değişince görünümü yeniler.
@propertyWrapper
struct Enhancement: DynamicProperty {
    @AppStorage(EnhancementPlan.framesKey) private var addsFrames = EnhancementPlan.atFirst.addsFrames
    @AppStorage(EnhancementPlan.sizeKey) private var enlarges = EnhancementPlan.atFirst.enlarges
    @AppStorage(EnhancementPlan.colorKey) private var color = EnhancementPlan.atFirst.color
    @AppStorage(EnhancementPlan.sharpnessKey) private var sharpens = EnhancementPlan.atFirst.sharpens
    @AppStorage(EnhancementStrength.storageKey) private var strength = EnhancementStrength.clear

    var wrappedValue: EnhancementPlan {
        get { EnhancementPlan(addsFrames: addsFrames, enlarges: enlarges, color: color, sharpens: sharpens, strength: strength) }
        nonmutating set {
            if newValue.addsFrames != addsFrames { addsFrames = newValue.addsFrames }
            if newValue.enlarges != enlarges { enlarges = newValue.enlarges }
            if newValue.color != color { color = newValue.color }
            if newValue.sharpens != sharpens { sharpens = newValue.sharpens }
            if newValue.strength != strength { strength = newValue.strength }
        }
    }

    @MainActor var projectedValue: Binding<EnhancementPlan> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }
}

/// O an oynayan görüntüde hangi seçeneğin neden çalışmadığı.
@MainActor
struct EnhancementLimits {
    var frames: String?
    var size: String?
    var color: String?
    var sharpness: String?
    /// "25 → 50 FPS".
    var frameChange: String?
    /// Kare hızı açık ama telefon ara kareyi bir süreliğine bıraktı.
    var framesNote: String?

    init() {}

    init(embedded: (any EmbeddedPlayback)?, facts: StreamFacts, badges: [String]) {
        let engine = PlayerEngine.inUse(embedded)
        let rate = BoostStatus.shared.rate ?? facts.knownRate ?? 0
        if (23...31).contains(rate) { frameChange = "\(rate) → \(rate * 2) FPS" }
        if engine != .vlc, engine != .mdk, engine != .mpv, badges.contains(where: { ["HDR10", "HDR10+", "HLG", "Dolby Vision"].contains($0) }) {
            let reason = "HDR görüntüye dokunulmaz"
            (frames, size, color, sharpness) = (reason, reason, reason, reason)
            return
        }
        if let embedded, !embedded.canEnhance {
            let reason = "\(engine.shortName) bu yayında desteklemiyor"
            (frames, size, color, sharpness) = (reason, reason, reason, reason)
            return
        }
        if engine == .vlc { sharpness = "VLC desteklemiyor" }
        if let embedded, !embedded.boosts {
            frames = "\(engine.shortName) desteklemiyor"
            size = frames
        } else if let reason = Self.missingModels {
            (frames, size) = (reason, reason)
        } else {
            if rate > 31 { frames = "Zaten \(rate) FPS" } else { framesNote = BoostStatus.shared.pause?.text }
            if facts.height >= 1000 { size = "Zaten \(facts.height > 1500 ? "4K" : "1080p")" }
        }
    }

    /// Açık seçeneklerden en az biri bu yayında çalışabiliyor mu.
    func allows(_ plan: EnhancementPlan) -> Bool {
        (plan.addsFrames && frames == nil) || (plan.enlarges && size == nil)
            || (plan.color != .off && color == nil) || (plan.sharpens && sharpness == nil)
    }

    private static let missingModels: String? = {
        #if targetEnvironment(simulator)
        return nil
        #else
        guard #available(iOS 26.0, *) else { return "iOS 26 gerekir" }
        return PictureBooster.isSupported ? nil : "Bu iPhone desteklemiyor"
        #endif
    }()
}
