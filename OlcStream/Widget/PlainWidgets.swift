import StreamCore
import SwiftUI
import WidgetKit

/// Ayarı olmayan widget'lar. Bazı telefonlarda iPhone uygulamanın ayar kaydını bulamıyor,
/// "Widget'ı Düzenle" ile ayarlanan widget'lar o zaman hep gri kalıyor. Bunlar o kayda gerek duymaz.
struct PlainWidgets: WidgetBundle {
    var body: some Widget {
        PlainWeatherWidget()
        PlainRadarWidget()
        PlainFilmsWidget()
        PlainSeriesWidget()
    }
}

/// Ayar istemeyen sağlayıcı.
struct PlainProvider<Entry: TimelineEntry & Sendable>: TimelineProvider {
    let blank: Entry
    let load: @Sendable (CGSize) async -> Timeline<Entry>

    func placeholder(in context: Context) -> Entry { blank }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        let size = context.displaySize
        Task { completion(await load(size).entries.first ?? blank) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        let size = context.displaySize
        Task { completion(await load(size)) }
    }
}

struct PlainWeatherWidget: Widget {
    private static let provider = PlainProvider(blank: WeatherEntry(date: .now)) { _ in
        let entry = await WeatherWidgetProvider().entry(for: WeatherChoice())
        return Timeline(entries: [entry], policy: entry.refresh)
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "havaAyarsiz", provider: Self.provider) { entry in
            WeatherWidgetView(entry: entry)
                .modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Hava durumu (ayarsız)"))
        .description(tr("Öteki widget'lar gri kalıyorsa bunu kullan."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct PlainRadarWidget: Widget {
    private static let provider = PlainProvider(blank: RadarEntry(date: .now)) { size in
        Timeline(entries: [await RadarProvider().entry(for: RadarChoice(), size: size)], policy: .after(.now.addingTimeInterval(20 * 60)))
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "radarAyarsiz", provider: Self.provider) { entry in
            RadarWidgetView(entry: entry).widgetURL(URL(string: "olcstream://sayfa/radar"))
        }
        .configurationDisplayName(tr("Hava radarı (ayarsız)"))
        .description(tr("Öteki widget'lar gri kalıyorsa bunu kullan."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
