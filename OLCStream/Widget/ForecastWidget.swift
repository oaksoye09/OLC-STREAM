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
        .description("Üstündeki iki düğmeyle saatlik ve günlük tahmin arasında geçilir. Orta boyda, yağış yaklaşınca grafiği de görünür. Kilit ekranında saatlik mi günlük mü olacağını ayarından seçersin.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct ForecastChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Saatlik ve günlük tahmin"

    @Parameter(title: "Konum")
    var location: WeatherPlace?

    @Parameter(title: "Arka plan", default: .dynamic)
    var background: WeatherBackground

    @Parameter(title: "Simge stili", default: .filled)
    var symbols: WeatherSymbols

    @Parameter(title: "İki saatte bir", default: false)
    var isEveryTwoHours: Bool

    @Parameter(title: "Tahmin", default: .hourly)
    var lockForecast: LockForecast

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .accessoryRectangular) {
            Summary {
                \.$location
                \.$lockForecast
                \.$isEveryTwoHours
            }
        } otherwise: {
            Summary {
                \.$location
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
        await entry(for: choice)
    }

    func timeline(for choice: ForecastChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.weather == nil ? 10 * 60 : 30 * 60)))
    }

    private func entry(for choice: ForecastChoice) async -> WeatherEntry {
        var entry = await WeatherWidgetProvider().entry(for: weather(choice))
        entry.lockForecast = choice.lockForecast
        return entry
    }

    private func weather(_ choice: ForecastChoice) -> WeatherChoice {
        var weather = WeatherChoice()
        weather.location = choice.location
        weather.background = choice.background
        weather.symbols = choice.symbols
        weather.isEveryTwoHours = choice.isEveryTwoHours
        weather.smallLayout = .forecast
        return weather
    }
}
