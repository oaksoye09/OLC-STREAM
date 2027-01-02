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
        case .purple: tr("Mor")
        case .blue: tr("Mavi")
        case .red: tr("Kırmızı")
        case .green: tr("Yeşil")
        case .orange: tr("Turuncu")
        case .pink: tr("Pembe")
        case .gold: tr("Altın")
        case .turquoise: tr("Turkuaz")
        case .navy: tr("Lacivert")
        case .burgundy: tr("Bordo")
        case .lilac: tr("Lila")
        case .silver: tr("Gümüş")
        case .black: tr("Siyah")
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
        guard defaults.bool(forKey: dailyKey), IconPace.isDue(last: defaults.object(forKey: changedKey) as? Date, hours: IconChange.savedHours) else { return false }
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
    case inOrder = "sirayla"
    case random = "rastgele"

    static let storageKey = "simgeDegisimi"
    static let hoursKey = "simgeSuresi"
    static let defaultHours = 24

    static var saved: IconChange { UserDefaults.standard.string(forKey: storageKey).flatMap(IconChange.init) ?? .random }
    static var savedHours: Int { UserDefaults.standard.object(forKey: hoursKey) as? Int ?? defaultHours }

    static func title(hours: Int) -> String { hours < 24 ? tr("\(hours) saat") : tr("\(hours) saat (\(hours / 24) gün)") }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .inOrder: tr("Otomatik (sırayla)")
        case .random: tr("Otomatik (rastgele)")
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
        case .crescentPlay: tr("Ay play")
        case .flag: tr("Ay yıldız")
        case .purpleCrescentPlay: tr("Mor ay play")
        case .purpleFlag: tr("Mor ay yıldız")
        case .crescent: tr("Hilal")
        case .cappadocia: tr("Kapadokya")
        case .bosphorus: tr("Boğaz")
        case .maidensTower: tr("Kız Kulesi")
        case .aurora: tr("Kutup ışığı")
        case .lighthouse: tr("Deniz feneri")
        case .spring: tr("Bahar")
        case .curtain: tr("Perde")
        case .popcorn: tr("Mısır")
        case .television: tr("Eski TV")
        case .neon: "Neon"
        case .space: tr("Uzay")
        case .record: tr("Plak")
        case .ataturk: tr("Atatürk")
        case .fatih: tr("Fatih Sultan Mehmet")
        case .pearlEarring: tr("İnci Küpeli Kız")
        case .monaLisa: "Mona Lisa"
        case .tortoiseTrainer: tr("Kaplumbağa Terbiyecisi")
        case .starryNight: tr("Yıldızlı Gece")
        case .vanGogh: "Van Gogh"
        case .sunflowers: tr("Ayçiçekleri")
        case .wheatfield: tr("Buğday Tarlası")
        case .greatWave: tr("Büyük Dalga")
        case .sunrise: tr("Gün Doğumu")
        case .parasol: tr("Şemsiyeli Kadın")
        case .scream: tr("Çığlık")
        case .kiss: tr("Öpücük")
        case .moon: tr("Ay")
        case .sun: tr("Güneş")
        case .stars: tr("Yıldızlar")
        case .daylight: tr("Aydınlık")
        case .forest: tr("Orman")
        case .desert: tr("Çöl")
        case .sailboat: tr("Yelkenli")
        case .snow: tr("Karlı köy")
        case .peach: tr("Şeftali")
        case .flame: tr("Alev")
        case .nightPurple: tr("Gece moru")
        case .rainBlue: tr("Yağmur mavisi")
        case .cloudGray: tr("Bulut grisi")
        case .sunlight: tr("Gün ışığı")
        case .nebula: tr("Bulutsu")
        case .nebulaLight: tr("Bulutsu ışığı")
        case .glowingNight: tr("Parlayan gece")
        case .northBlue: tr("Kuzey mavisi")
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
        case .art: tr("Sanat")
        case .classic: tr("Klasik")
        case .moons: tr("Ay ve yıldız")
        case .views: tr("Manzaralar")
        case .screen: tr("Ekran ve müzik")
        case .sky: tr("Gökyüzü renkleri")
        case .colors: tr("Renkler")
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
        case .cyan: tr("Camgöbeği")
        case .slate: tr("Arduvaz mavisi")
        case .mono: tr("Siyah beyaz")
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
    convenience init(rgb: UInt32) {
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
    @AppStorage(Palette.storageKey) private var theme = ""

    func body(content: Content) -> some View {
        let plain = PlainColor(rawValue: menu)
        let color = AppColor(rawValue: menu) ?? icon
        // Menü rengi ayrıca seçilmediyse temanın vurgu rengi geçerlidir.
        let accent = menu.isEmpty ? Palette.find(theme).accentColor : nil
        let tint = accent ?? plain?.tint ?? color.tint
        // Koyu görünümde beyaza dönen renklerde açık anahtar göz alıyor, açık mı kapalı mı belli olmuyordu.
        let isPale = accent == nil && (plain.map { $0 == .mono } ?? [.black, .silver].contains(color))
        content
            .tint(tint)
            .environment(\.menuTint, tint)
            .toggleStyle(SwitchToggleStyle(tint: isPale ? Self.softWhite : tint))
    }
}
