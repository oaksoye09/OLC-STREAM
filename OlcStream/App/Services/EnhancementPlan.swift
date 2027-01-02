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
        case .off: tr("Kapalı")
        case .natural: tr("Doğal")
        case .dynamic: tr("Dinamik")
        case .cinema: tr("Sinema")
        }
    }

    /// Değişmeyen görüntüye eklenen paylar.
    var contrast: Float { [.natural: 0.05, .dynamic: 0.08, .cinema: 0.06][self] ?? 0 }
    var saturation: Float { [.natural: 0.15, .dynamic: 0.28, .cinema: -0.05][self] ?? 0 }
}

/// Rengin ya da keskinliğin ne kadar değişeceği. İkisinin gücü ayrı seçilir.
enum EnhancementStrength: String, CaseIterable, Identifiable {
    case light
    case clear
    case strong
    case maximum

    var id: Self { self }

    var name: String {
        switch self {
        case .light: tr("Hafif")
        case .clear: tr("Belirgin")
        case .strong: tr("Güçlü")
        case .maximum: tr("Maksimum")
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
    /// Kapalıyken seçimler saklanır ama hiçbiri uygulanmaz.
    var isEnabled = true
    /// 25 karelik yayını 50 kareye çıkarır.
    var addsFrames = false
    /// Düşük çözünürlüklü görüntüyü büyütür.
    var enlarges = false
    var color = EnhancementColor.off
    var colorStrength = EnhancementStrength.clear
    var sharpens = false
    var sharpness = EnhancementStrength.clear

    var isOn: Bool { isEnabled && (addsFrames || enlarges || color != .off || sharpens) }
    /// Görüntüye uygulanacak olan. Hepsi kapatıldıysa boştur.
    var applied: EnhancementPlan { isEnabled ? self : EnhancementPlan(isEnabled: false) }
    /// Karelerin telefonun yapay zekâ çipinden geçmesi gerekiyor mu.
    var needsModels: Bool { addsFrames || enlarges }

    static let enabledKey = "iyilestirmeAcik"
    static let framesKey = "iyilestirmeKareHizi"
    static let sizeKey = "iyilestirmeCozunurluk"
    static let colorKey = "iyilestirmeRenk"
    static let sharpnessKey = "iyilestirmeKeskinlik"
    static let colorStrengthKey = "canliIyilestirmeGucu"
    static let sharpnessStrengthKey = "iyilestirmeKeskinlikGucu"
    static let keys = [enabledKey, framesKey, sizeKey, colorKey, sharpnessKey, colorStrengthKey, sharpnessStrengthKey]

    /// Eskiden rengin ve keskinliğin gücü ortaktı, keskinlik onunla başlar.
    static let sharpnessAtFirst = UserDefaults.standard.string(forKey: colorStrengthKey).flatMap(EnhancementStrength.init) ?? .clear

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
}

/// Seçilenleri okuyup saklar, değişince görünümü yeniler.
@propertyWrapper
struct Enhancement: DynamicProperty {
    @AppStorage(EnhancementPlan.enabledKey) private var isEnabled = true
    @AppStorage(EnhancementPlan.framesKey) private var addsFrames = EnhancementPlan.atFirst.addsFrames
    @AppStorage(EnhancementPlan.sizeKey) private var enlarges = EnhancementPlan.atFirst.enlarges
    @AppStorage(EnhancementPlan.colorKey) private var color = EnhancementPlan.atFirst.color
    @AppStorage(EnhancementPlan.sharpnessKey) private var sharpens = EnhancementPlan.atFirst.sharpens
    @AppStorage(EnhancementPlan.colorStrengthKey) private var colorStrength = EnhancementStrength.clear
    @AppStorage(EnhancementPlan.sharpnessStrengthKey) private var sharpness = EnhancementPlan.sharpnessAtFirst

    /// Görüntüye uygulanacak olan. Ayarlar `$` ile okunur ve değiştirilir.
    var wrappedValue: EnhancementPlan { chosen.applied }

    private var chosen: EnhancementPlan {
        get {
            EnhancementPlan(
                isEnabled: isEnabled, addsFrames: addsFrames, enlarges: enlarges, color: color, colorStrength: colorStrength,
                sharpens: sharpens, sharpness: sharpness)
        }
        nonmutating set {
            if newValue.isEnabled != isEnabled { isEnabled = newValue.isEnabled }
            if newValue.addsFrames != addsFrames { addsFrames = newValue.addsFrames }
            if newValue.enlarges != enlarges { enlarges = newValue.enlarges }
            if newValue.color != color { color = newValue.color }
            if newValue.sharpens != sharpens { sharpens = newValue.sharpens }
            if newValue.colorStrength != colorStrength { colorStrength = newValue.colorStrength }
            if newValue.sharpness != sharpness { sharpness = newValue.sharpness }
        }
    }

    @MainActor var projectedValue: Binding<EnhancementPlan> {
        Binding(get: { chosen }, set: { chosen = $0 })
    }
}

/// O an oynayan görüntüde hangi seçeneğin neden çalışmadığı.
@MainActor
struct EnhancementLimits {
    var frames: String?
    var size: String?
    var color: String?
    var sharpness: String?
    /// Keskinliğin gücü bu oynatıcıda seçilebiliyor mu.
    var hasSharpnessStrength = true
    /// "25 → 50 FPS".
    var frameChange: String?
    /// Kare hızı açık ama telefon ara kareyi bir süreliğine bıraktı.
    var framesNote: String?
    /// Renk çalışır ama bir bedeli var.
    var colorNote: String?

    init() {}

    init(embedded: (any EmbeddedPlayback)?, facts: StreamFacts, badges: [String]) {
        let engine = PlayerEngine.inUse(embedded)
        let rate = BoostStatus.shared.rate ?? facts.knownRate ?? 0
        if (23...31).contains(rate) { frameChange = tr("\(rate) → \(rate * 2) FPS") }
        if engine != .vlc, engine != .mdk, engine != .mpv, badges.contains(where: { ["HDR10", "HDR10+", "HLG", "Dolby Vision"].contains($0) }) {
            let reason = tr("HDR görüntüye dokunulmaz")
            (frames, size, color, sharpness) = (reason, reason, reason, reason)
            return
        }
        if let embedded, !embedded.canEnhance {
            let reason = tr("\(engine.shortName) bu yayında desteklemiyor")
            (frames, size, color, sharpness) = (reason, reason, reason, reason)
            return
        }
        if engine == .vlc { (colorNote, sharpness) = (tr("VLC'de telefonu ısıtabilir"), tr("VLC desteklemiyor")) }
        hasSharpnessStrength = engine != .mdk
        if let embedded, !embedded.boosts {
            frames = tr("\(engine.shortName) desteklemiyor")
            size = frames
        } else if let reason = Self.missingModels {
            (frames, size) = (reason, reason)
        } else {
            if rate > 31 { frames = tr("Zaten \(rate) FPS") } else { framesNote = BoostStatus.shared.pause?.text }
            if facts.height >= 1000 { size = tr("Zaten \(facts.height > 1500 ? "4K" : "1080p")") }
        }
    }

    /// Açık seçeneklerden en az biri bu yayında çalışabiliyor mu.
    func allows(_ plan: EnhancementPlan) -> Bool {
        plan.isOn && ((plan.addsFrames && frames == nil) || (plan.enlarges && size == nil)
            || (plan.color != .off && color == nil) || (plan.sharpens && sharpness == nil))
    }

    private static let missingModels: String? = {
        #if targetEnvironment(simulator)
        return nil
        #else
        guard #available(iOS 26.0, *) else { return "iOS 26 gerekir" }
        return PictureBooster.isSupported ? nil : tr("Bu iPhone desteklemiyor")
        #endif
    }()
}
