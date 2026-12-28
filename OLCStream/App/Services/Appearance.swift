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

    static let iconKey = "simgeRengi"
    static let alwaysDarkKey = "simgeHepKoyu"
    static let dailyKey = "simgeHerGun"
    static let menuKey = "menuRengi"
    private static let dayKey = "simgeGunu"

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

    /// Seçilen simgeyi telefona uygular. Simge zaten oysa iPhone uyarısı çıkmaz.
    @MainActor
    static func applyIcon() async {
        let name = icon.iconName(alwaysDark: UserDefaults.standard.bool(forKey: alwaysDarkKey))
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != name else { return }
        try? await app.setAlternateIconName(name)
    }

    /// Uygulama açılınca çağrılır: yedekten gelen seçimi uygular, "Her gün başka renk" açıksa
    /// günün ilk açılışında sıradaki renge geçer.
    @MainActor
    static func refreshIcon(now: Date = .now) async {
        let defaults = UserDefaults.standard
        let today = Calendar.current.startOfDay(for: now)
        let last = defaults.object(forKey: dayKey) as? Date ?? .distantPast
        if defaults.bool(forKey: dailyKey), last < today {
            defaults.set(today, forKey: dayKey)
            let next = (allCases.firstIndex(of: icon)! + 1) % allCases.count
            defaults.set(allCases[next].rawValue, forKey: iconKey)
        }
        await applyIcon()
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
    @AppStorage(AppColor.menuKey) private var menu = ""
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple

    func body(content: Content) -> some View {
        content.tint(PlainColor(rawValue: menu)?.tint ?? (AppColor(rawValue: menu) ?? icon).tint)
    }
}
