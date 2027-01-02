import StreamCore
import SwiftUI

/// Açık veya koyu görünüm.
enum ColorMode: String, CaseIterable, Identifiable {
    case system = "telefon"
    case night = "gece"
    case light = "acik"
    case dark = "koyu"

    static let storageKey = "gorunumModu"
    private static let nightStart = 23
    private static let nightEnd = 6

    var id: String { rawValue }

    var name: String {
        switch self {
        case .system: tr("Telefonla aynı")
        case .night: tr("23:00-06:00 arası koyu")
        case .light: tr("Her zaman açık")
        case .dark: tr("Her zaman koyu")
        }
    }

    func scheme(at date: Date) -> ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        case .night:
            let hour = Calendar.current.component(.hour, from: date)
            return hour >= Self.nightStart || hour < Self.nightEnd ? .dark : .light
        }
    }

    /// Gece modunun bir sonraki değişme anı.
    static func nextChange(after date: Date) -> Date {
        [nightStart, nightEnd]
            .compactMap { Calendar.current.nextDate(after: date, matching: DateComponents(hour: $0, minute: 0), matchingPolicy: .nextTime) }
            .min() ?? date.addingTimeInterval(60 * 60)
    }
}

enum TextStyle: String, CaseIterable, Identifiable {
    case standard = "standart"
    case rounded = "yuvarlak"
    case serif = "klasik"
    case monospaced = "daktilo"

    static let storageKey = "yaziStili"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: tr("Standart")
        case .rounded: tr("Yuvarlak")
        case .serif: tr("Klasik")
        case .monospaced: tr("Daktilo")
        }
    }

    var design: Font.Design? {
        switch self {
        case .standard: nil
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

/// Telefonun yazı boyutuna göre daha küçük veya daha büyük yazı.
enum TextScale: String, CaseIterable, Identifiable {
    case small = "kucuk"
    case medium = "orta"
    case large = "buyuk"

    static let storageKey = "yaziBoyutu"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .small: tr("Küçük")
        case .medium: tr("Orta")
        case .large: tr("Büyük")
        }
    }

    func applied(to size: DynamicTypeSize) -> DynamicTypeSize {
        let steps =
            switch self {
            case .small: -2
            case .medium: 0
            case .large: 2
            }
        let all = DynamicTypeSize.allCases
        guard let index = all.firstIndex(of: size) else { return size }
        return all[min(max(index + steps, 0), all.count - 1)]
    }
}

/// Yana kaydırılan sıralardaki afişlerin genişliği.
enum PosterSize: String, CaseIterable, Identifiable {
    case small = "kucuk"
    case medium = "orta"
    case large = "buyuk"

    static let storageKey = "afisBoyutu"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .small: tr("Küçük")
        case .medium: tr("Normal")
        case .large: tr("Büyük")
        }
    }

    var width: CGFloat {
        switch self {
        case .small: 108
        case .medium: 136
        case .large: 172
        }
    }
}

enum EpisodeLayout: String, CaseIterable, Identifiable {
    case vertical = "dikey"
    case horizontal = "yatay"

    static let storageKey = "bolumDuzeni"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .vertical: tr("Alt alta")
        case .horizontal: tr("Yan yana")
        }
    }
}

private struct PosterWidth: ViewModifier {
    @AppStorage(PosterSize.storageKey) private var size = PosterSize.medium

    func body(content: Content) -> some View { content.frame(width: size.width) }
}

extension View {
    /// Afişe Görünüm ayarında seçilen genişliği verir.
    func posterWidth() -> some View { modifier(PosterWidth()) }
}

/// Görünüm ayarlarının bütün uygulamaya uygulanan kısmı.
struct AppStyle: ViewModifier {
    @AppStorage(ColorMode.storageKey) private var mode = ColorMode.system
    @AppStorage(TextStyle.storageKey) private var textStyle = TextStyle.standard
    @AppStorage(TextScale.storageKey) private var textScale = TextScale.medium
    @AppStorage(Palette.storageKey) private var theme = ""
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    @Environment(\.dynamicTypeSize) private var systemSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now

    func body(content: Content) -> some View {
        content
            .modifier(MenuTint())
            .modifier(LanguageSpace(language: language))
            .fontDesign(textStyle.design)
            .dynamicTypeSize(textScale.applied(to: systemSize))
            .preferredColorScheme(Palette.find(theme).scheme ?? mode.scheme(at: now))
            .onChange(of: theme) { ThemePaint.use(Palette.find(theme)) }
            .task(id: [mode == .night, scenePhase == .active]) {
                now = .now
                while mode == .night, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(max(1, ColorMode.nextChange(after: .now).timeIntervalSinceNow)))
                    now = .now
                }
            }
    }
}
