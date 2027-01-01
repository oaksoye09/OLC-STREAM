import StreamCore
import SwiftUI

/// Simge ve menü renkleri.
enum AppColor: String, CaseIterable, Identifiable {
    case purple = "mor"
    case blue = "mavi"
    case red = "kirmizi"
    case green = "yesil"
    case orange = "turuncu"
    case pink = "pembe"
    case gold = "altin"
    case turquoise = "turkuaz"
    case navy = "lacivert"
    case burgundy = "bordo"
    case lilac = "lila"
    case silver = "gumus"
    case black = "siyah"

    static let iconKey = "simgeRengi"
    static let alwaysDarkKey = "simgeHepKoyu"
    static let dailyKey = "simgeHerGun"
    static let menuKey = "menuRengi"
    private static let changedKey = "simgeGunu"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .purple: "Mor"
        case .blue: "Mavi"
        case .red: "Kırmızı"
        case .green: "Yeşil"
        case .orange: "Turuncu"
        case .pink: "Pembe"
        case .gold: "Altın"
        case .turquoise: "Turkuaz"
        case .navy: "Lacivert"
        case .burgundy: "Bordo"
        case .lilac: "Lila"
        case .silver: "Gümüş"
        case .black: "Siyah"
        }
    }

    /// Yazı ve düğmelerde okunaklı kalan ton. Koyu modda daha açıktır.
    var tint: Color {
        let (light, dark): (UInt32, UInt32) =
            switch self {
            case .purple: (0x7B3FF2, 0xA98CFF)
            case .blue: (0x0A66E0, 0x5AB0FF)
            case .red: (0xD0182B, 0xFF6B74)
            case .green: (0x0B7D43, 0x3FDC85)
            case .orange: (0xB84A00, 0xFFA040)
            case .pink: (0xCB1478, 0xFF77BE)
            case .gold: (0x8A6100, 0xF5CC4A)
            case .turquoise: (0x007A78, 0x3FE0D4)
            case .navy: (0x1B3A9E, 0x8FA8FF)
            case .burgundy: (0x8E0F2E, 0xFF7A99)
            case .lilac: (0x7A4BC8, 0xD3B5FF)
            case .silver: (0x5A6272, 0xC9CFDB)
            case .black: (0x1C1C1E, 0xF2F2F7)
            }
        return Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    var picture: String { "simge-\(rawValue)" }

    /// `nil` uygulamanın asıl simgesidir.
    private func iconName(alwaysDark: Bool) -> String? {
        if alwaysDark { return "AppIcon-\(rawValue)Koyu" }
        return self == .purple ? nil : "AppIcon-\(rawValue)"
    }

    static var icon: AppColor {
        UserDefaults.standard.string(forKey: iconKey).flatMap(AppColor.init) ?? .purple
    }

    private static var chosenIconName: String? {
        IconTheme.chosen?.iconName ?? icon.iconName(alwaysDark: UserDefaults.standard.bool(forKey: alwaysDarkKey))
    }

    /// Seçilen simgeyi telefona uygular. Simge zaten oysa iPhone uyarısı çıkmaz.
    @MainActor
    static func applyIcon() async {
        let name = chosenIconName
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != name else { return }
        try? await app.setAlternateIconName(name)
    }

    /// Uygulamadan çıkınca çağrılır, süresi geldiyse başka simgeye geçer.
    /// iPhone arka planda değişikliğe izin vermezse seçim saklı kalır, uygulama açılınca uygulanır.
    @MainActor
    static func shuffleIcon() {
        guard takeNext() else { return }
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await applyIcon()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// iPhone uygulamayı arka planda uyandırınca denenir. Olmazsa eski simge kalır, açılışta uyarı çıkmaz.
    @MainActor
    static func shuffleIconInBackground() async {
        let defaults = UserDefaults.standard
        let keys = [IconTheme.storageKey, iconKey, changedKey]
        let old = keys.map { defaults.object(forKey: $0) }
        guard takeNext() else { return }
        await applyIcon()
        guard UIApplication.shared.alternateIconName != chosenIconName else { return }
        for (key, value) in zip(keys, old) { defaults.set(value, forKey: key) }
    }

    /// Süresi geldiyse sıradaki ya da rastgele bir simgeyi seçer.
    private static func takeNext() -> Bool {
        let defaults = UserDefaults.standard
        let change = IconChange.saved
        guard change != .off, IconPace.isDue(last: defaults.object(forKey: changedKey) as? Date, hours: IconChange.savedHours) else { return false }
        // Açık grupların simgeleri sayfadaki sırayla dizilir.
        let groups = IconGroup.shuffled
        var names = groups.flatMap { $0.themes.map(\.rawValue) }
        if groups.contains(.colors) { names += allCases.map { colorMark + $0.rawValue } }
        let current = IconTheme.chosen?.rawValue ?? colorMark + icon.rawValue
        let next = change == .inOrder ? IconPace.next(after: current, in: names) : names.filter { $0 != current }.randomElement()
        guard let next else { return false }
        defaults.set(Date.now, forKey: changedKey)
        if next.hasPrefix(colorMark) {
            defaults.set("", forKey: IconTheme.storageKey)
            defaults.set(String(next.dropFirst(colorMark.count)), forKey: iconKey)
        } else {
            defaults.set(next, forKey: IconTheme.storageKey)
        }
        return true
    }

    private static let colorMark = "renk:"
}

/// Uygulama simgesi kendiliğinden nasıl değişir.
enum IconChange: String, CaseIterable, Identifiable {
    case off = "kapali"
    case inOrder = "sirayla"
    case random = "rastgele"

    static let storageKey = "simgeDegisimi"
    static let hoursKey = "simgeSuresi"
    static let defaultHours = 24

    /// Eskiden yalnızca "Günlük karışık" vardı, açık bırakan için rastgele sürer.
    static var initial: IconChange { UserDefaults.standard.bool(forKey: AppColor.dailyKey) ? .random : .off }
    static var saved: IconChange { UserDefaults.standard.string(forKey: storageKey).flatMap(IconChange.init) ?? initial }
    static var savedHours: Int { UserDefaults.standard.object(forKey: hoursKey) as? Int ?? defaultHours }

    static func title(hours: Int) -> String { hours < 24 ? "\(hours) saat" : "\(hours) saat (\(hours / 24) gün)" }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: "Kapalı"
        case .inOrder: "Otomatik (sırayla)"
        case .random: "Otomatik (rastgele)"
        }
    }
}

/// Çizimli simgeler. Kaynakları Tasarim/temalar klasöründedir.
enum IconTheme: String, CaseIterable, Identifiable {
    case crescentPlay = "ayplay"
    case flag = "ayyildiz"
    case purpleCrescentPlay = "ayplaymor"
    case purpleFlag = "ayyildizmor"
    case crescent = "hilal"
    case cappadocia = "kapadokya"
    case bosphorus = "bogaz"
    case maidensTower = "kizkulesi"
    case aurora = "kutup"
    case lighthouse = "fener"
    case spring = "bahar"
    case curtain = "perde"
    case popcorn = "misir"
    case television = "retrotv"
    case neon
    case space = "uzay"
    case record = "plak"
    case ataturk
    case fatih
    case pearlEarring = "inci"
    case monaLisa = "monalisa"
    case tortoiseTrainer = "kaplumbaga"
    case starryNight = "yildizli"
    case vanGogh = "vangogh"
    case sunflowers = "aycicek"
    case wheatfield = "kargalar"
    case greatWave = "dalga"
    case sunrise = "gundogumu"
    case parasol = "semsiye"
    case scream = "ciglik"
    case kiss = "opucuk"
    case moon = "ay"
    case sun = "gunes"
    case stars = "yildizlar"
    case daylight = "aydinlik"
    case forest = "orman"
    case desert = "col"
    case sailboat = "yelkenli"
    case snow = "karli"
    case peach = "seftali"
    case flame = "alev"
    case nightPurple = "gecemoru"
    case rainBlue = "yagmurmavisi"
    case cloudGray = "bulutgrisi"
    case sunlight = "gunisigi"
    case nebula = "bulutsu"
    case nebulaLight = "bulutsuisik"
    case glowingNight = "parlayangece"
    case northBlue = "kuzeymavisi"

    /// Boşsa renkli simge kullanılır.
    static let storageKey = "simgeTemasi"

    static let moons: [IconTheme] = [.crescentPlay, .flag, .purpleCrescentPlay, .purpleFlag, .crescent]
    static let views: [IconTheme] = [.cappadocia, .bosphorus, .maidensTower, .aurora, .lighthouse, .spring]
    static let screen: [IconTheme] = [.curtain, .popcorn, .television, .neon, .space, .record]

    /// Telif süresi dolmuş tablolar ve Atatürk'ün kamu malı bir fotoğrafı.
    static let art: [IconTheme] = [
        .ataturk, .fatih, .pearlEarring, .monaLisa, .tortoiseTrainer, .starryNight, .vanGogh, .sunflowers,
        .wheatfield, .greatWave, .sunrise, .parasol, .scream, .kiss,
    ]
    static let classic: [IconTheme] = [.moon, .sun, .stars, .daylight, .forest, .desert, .sailboat, .snow]

    static let sky: [IconTheme] = [.peach, .flame, .nightPurple, .rainBlue, .cloudGray,
        .sunlight, .nebula, .nebulaLight, .glowingNight, .northBlue,
    ]

    static var chosen: IconTheme? {
        UserDefaults.standard.string(forKey: storageKey).flatMap(IconTheme.init)
    }

    var id: String { rawValue }
    var iconName: String { "AppIcon-tema-\(rawValue)" }
    var picture: String { "simge-tema-\(rawValue)" }

    var name: String {
        switch self {
        case .crescentPlay: "Ay play"
        case .flag: "Ay yıldız"
        case .purpleCrescentPlay: "Mor ay play"
        case .purpleFlag: "Mor ay yıldız"
        case .crescent: "Hilal"
        case .cappadocia: "Kapadokya"
        case .bosphorus: "Boğaz"
        case .maidensTower: "Kız Kulesi"
        case .aurora: "Kutup ışığı"
        case .lighthouse: "Deniz feneri"
        case .spring: "Bahar"
        case .curtain: "Perde"
        case .popcorn: "Mısır"
        case .television: "Eski TV"
        case .neon: "Neon"
        case .space: "Uzay"
        case .record: "Plak"
        case .ataturk: "Atatürk"
        case .fatih: "Fatih Sultan Mehmet"
        case .pearlEarring: "İnci Küpeli Kız"
        case .monaLisa: "Mona Lisa"
        case .tortoiseTrainer: "Kaplumbağa Terbiyecisi"
        case .starryNight: "Yıldızlı Gece"
        case .vanGogh: "Van Gogh"
        case .sunflowers: "Ayçiçekleri"
        case .wheatfield: "Buğday Tarlası"
        case .greatWave: "Büyük Dalga"
        case .sunrise: "Gün Doğumu"
        case .parasol: "Şemsiyeli Kadın"
        case .scream: "Çığlık"
        case .kiss: "Öpücük"
        case .moon: "Ay"
        case .sun: "Güneş"
        case .stars: "Yıldızlar"
        case .daylight: "Aydınlık"
        case .forest: "Orman"
        case .desert: "Çöl"
        case .sailboat: "Yelkenli"
        case .snow: "Karlı köy"
        case .peach: "Şeftali"
        case .flame: "Alev"
        case .nightPurple: "Gece moru"
        case .rainBlue: "Yağmur mavisi"
        case .cloudGray: "Bulut grisi"
        case .sunlight: "Gün ışığı"
        case .nebula: "Bulutsu"
        case .nebulaLight: "Bulutsu ışığı"
        case .glowingNight: "Parlayan gece"
        case .northBlue: "Kuzey mavisi"
        }
    }
}

/// Simge sayfasının başlıkları. Kendiliğinden değişen simge yalnızca açık bırakılan gruplardan seçilir.
enum IconGroup: String, CaseIterable, Identifiable {
    case art = "sanat"
    case classic = "klasik"
    case moons = "ay"
    case views = "manzara"
    case sky = "gokyuzu"
    case screen = "ekran"
    case colors = "renk"

    /// Karışığa girmeyen gruplar, virgülle ayrılır.
    static let skippedKey = "simgeKarisikDisi"

    static var shuffled: [IconGroup] {
        let skipped = parse(UserDefaults.standard.string(forKey: skippedKey) ?? "")
        return allCases.filter { !skipped.contains($0) }
    }

    static func parse(_ text: String) -> Set<IconGroup> {
        Set(text.split(separator: ",").compactMap { IconGroup(rawValue: String($0)) })
    }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .art: "Sanat"
        case .classic: "Klasik"
        case .moons: "Ay ve yıldız"
        case .views: "Manzaralar"
        case .screen: "Ekran ve müzik"
        case .sky: "Gökyüzü renkleri"
        case .colors: "Renkler"
        }
    }

    var themes: [IconTheme] {
        switch self {
        case .art: IconTheme.art
        case .classic: IconTheme.classic
        case .moons: IconTheme.moons
        case .views: IconTheme.views
        case .screen: IconTheme.screen
        case .sky: IconTheme.sky
        case .colors: []
        }
    }
}

/// Simgesi olmayan, yalnızca menüde seçilen renkler.
enum PlainColor: String, CaseIterable, Identifiable {
    case cyan = "camgobegi"
    case slate = "arduvaz"
    case mono = "siyahBeyaz"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .cyan: "Camgöbeği"
        case .slate: "Arduvaz mavisi"
        case .mono: "Siyah beyaz"
        }
    }

    var tint: Color {
        let (light, dark): (UInt32, UInt32) =
            switch self {
            case .cyan: (0x00788C, 0x4FD8EB)
            case .slate: (0x475A78, 0x9DB2D3)
            case .mono: (0x1C1C1E, 0xF2F2F7)
            }
        return Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

extension UIColor {
    fileprivate convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1)
    }
}

/// Seçilen menü rengi. Seçilmediyse simgenin rengi kullanılır.
struct MenuTint: ViewModifier {
    /// Beyaz topuzdan ve kapalı anahtarın koyu grisinden ayrılan kırık beyaz.
    private static let softWhite = Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? 0xA6A6B0 : 0x48484A) })

    @AppStorage(AppColor.menuKey) private var menu = ""
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple

    func body(content: Content) -> some View {
        let plain = PlainColor(rawValue: menu)
        let color = AppColor(rawValue: menu) ?? icon
        let tint = plain?.tint ?? color.tint
        // Koyu görünümde beyaza dönen renklerde açık anahtar göz alıyor, açık mı kapalı mı belli olmuyordu.
        let isPale = plain.map { $0 == .mono } ?? [.black, .silver].contains(color)
        content
            .tint(tint)
            .environment(\.menuTint, tint)
            .toggleStyle(SwitchToggleStyle(tint: isPale ? Self.softWhite : tint))
    }
}
