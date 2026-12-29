import AppIntents
import StreamCore
import SwiftUI
import WidgetKit

/// Saatlik ve günlük tahmin, üstündeki iki düğmeyle değişir. Küçük boyda da ayar istemeden çalışır.
struct ForecastWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaTahmin", intent: ForecastChoice.self, provider: ForecastWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
                .modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName("Saatlik ve günlük tahmin")
        .description("Üstündeki iki düğmeyle saatlik ve günlük tahmin arasında geçilir. Orta boyda, yağış yaklaşınca grafiği de görünür.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ForecastChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Saatlik ve günlük tahmin"

    @Parameter(title: "Otomatik konum", default: true)
    var isAutomatic: Bool

    @Parameter(title: "İl, ilçe veya bölge")
    var place: String?

    @Parameter(title: "Arka plan", default: .dynamic)
    var background: WeatherBackground

    @Parameter(title: "Simge stili", default: .filled)
    var symbols: WeatherSymbols

    @Parameter(title: "İki saatte bir", default: false)
    var isEveryTwoHours: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$isAutomatic, .equalTo, true) {
            Summary {
                \.$isAutomatic
                \.$background
                \.$symbols
                \.$isEveryTwoHours
            }
        } otherwise: {
            Summary {
                \.$isAutomatic
                \.$place
                \.$background
                \.$symbols
                \.$isEveryTwoHours
            }
        }
    }
}

private struct ForecastWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: ForecastChoice, in context: Context) async -> WeatherEntry {
        await WeatherWidgetProvider().entry(for: weather(choice))
    }

    func timeline(for choice: ForecastChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await WeatherWidgetProvider().entry(for: weather(choice))
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    private func weather(_ choice: ForecastChoice) -> WeatherChoice {
        var weather = WeatherChoice()
        weather.isAutomatic = choice.isAutomatic
        weather.place = choice.place
        weather.background = choice.background
        weather.symbols = choice.symbols
        weather.isEveryTwoHours = choice.isEveryTwoHours
        weather.small = .forecast
        return weather
    }
}
