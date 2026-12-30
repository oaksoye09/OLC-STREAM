import AppIntents
import SwiftUI
import WidgetKit

/// Bir widget paketi en çok on widget alır, sonrakiler buradadır.
struct LockScreenWidgets: WidgetBundle {
    var body: some Widget {
        RadarWidget()
        NowPlayingWidget()
        RadioWidget()
        CalendarWidget()
        ShortcutsWidget()
        ShortcutButtonWidget()
        TeamWidget()
    }
}

/// Kilit ekranında uygulamanın bir bölümünü açan yuvarlak düğme.
struct ShortcutButtonWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "kisayolDugmesi", intent: ShortcutChoice.self, provider: ShortcutButtonProvider()) { entry in
            ShortcutButtonView(page: entry.page).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Bölüm aç")
        .description("Filmler, diziler, radyo, kameralar... Eklemeden sonra dokunup bölümü seç.")
        .supportedFamilies([.accessoryCircular])
    }
}

/// Değerler uygulamadaki `HomeScreenAction` ile aynıdır.
enum ShortcutPage: String, AppEnum {
    case live = "canli"
    case movies = "filmler"
    case series = "diziler"
    case radio = "radyo"
    case cameras = "kameralar"
    case newest = "yeniEklenenler"
    case suggestions = "neIzlesem"
    case continueWatching = "devamEt"
    case calendar = "takvim"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bölüm"
    static let caseDisplayRepresentations: [ShortcutPage: DisplayRepresentation] = [
        .live: "Canlı TV", .movies: "Filmler", .series: "Diziler", .radio: "Radyo", .cameras: "Kameralar",
        .newest: "Yeni eklenenler", .suggestions: "Ne izlesem?", .continueWatching: "Devam et", .calendar: "Takvim",
    ]

    /// Yuvarlağa sığan kısa ad ve simge.
    var label: (name: String, symbol: String) {
        switch self {
        case .live: ("Canlı", "tv")
        case .movies: ("Film", "film")
        case .series: ("Dizi", "rectangle.stack")
        case .radio: ("Radyo", "radio")
        case .cameras: ("Kamera", "video")
        case .newest: ("Yeni", "sparkles")
        case .suggestions: ("Öneri", "sparkles.tv")
        case .continueWatching: ("Devam", "play.circle")
        case .calendar: ("Takvim", "calendar")
        }
    }
}

struct ShortcutChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Bölüm aç"

    @Parameter(title: "Bölüm", default: .movies)
    var page: ShortcutPage
}

private struct ShortcutButtonEntry: TimelineEntry {
    let date: Date
    let page: ShortcutPage
}

private struct ShortcutButtonProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShortcutButtonEntry { ShortcutButtonEntry(date: .now, page: .movies) }

    func snapshot(for choice: ShortcutChoice, in context: Context) async -> ShortcutButtonEntry {
        ShortcutButtonEntry(date: .now, page: choice.page)
    }

    func timeline(for choice: ShortcutChoice, in context: Context) async -> Timeline<ShortcutButtonEntry> {
        Timeline(entries: [ShortcutButtonEntry(date: .now, page: choice.page)], policy: .never)
    }
}

private struct ShortcutButtonView: View {
    let page: ShortcutPage

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: page.label.symbol).font(.title3)
                Text(page.label.name).font(.system(size: 10, weight: .medium)).minimumScaleFactor(0.7).lineLimit(1)
            }
            .padding(4)
        }
        .widgetURL(URL(string: "olcstream://sayfa/\(page.rawValue)"))
    }
}
