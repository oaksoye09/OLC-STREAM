import AppIntents
import CoreLocation
import StreamCore
import SwiftUI
import WidgetKit

/// Yazılan yerin şimdiki havası. Konum izni istemez.
struct WeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "hava", intent: WeatherChoice.self, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Hava durumu")
        .description("Yerini yazmak için widget'a uzun bas.")
        .supportedFamilies([.systemSmall])
    }
}

struct WeatherChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hava durumu"

    @Parameter(title: "İl veya ilçe")
    var place: String?
}

struct WeatherEntry: TimelineEntry {
    let date: Date
    var place: String?
    var weather: Weather?
}

struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: WeatherChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: WeatherChoice, in context: Context) async -> Timeline<WeatherEntry> {
        Timeline(entries: [await entry(for: choice)], policy: .after(.now.addingTimeInterval(45 * 60)))
    }

    private func entry(for choice: WeatherChoice) async -> WeatherEntry {
        var entry = WeatherEntry(date: .now)
        guard let place = choice.place?.trimmingCharacters(in: .whitespaces), !place.isEmpty else { return entry }
        entry.place = place
        guard let location = try? await CLGeocoder().geocodeAddressString(place).first?.location else { return entry }
        entry.weather = await WeatherProvider.current(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, chosen: nil, keys: [:],
            http: WidgetFetcher())?.weather
        return entry
    }
}

private struct WeatherWidgetView: View {
    let entry: WeatherEntry

    var body: some View {
        if let weather = entry.weather, let place = entry.place {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.largeTitle)
                Spacer(minLength: 0)
                Text(weather.temperatureText).font(.system(size: 36, weight: .semibold))
                Text(weather.summary).font(.caption)
                Text(place).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "cloud.sun").font(.title2)
                Text(entry.place == nil ? "Uzun bas, Widget'ı Düzenle'den yerini yaz" : "Hava alınamadı").font(.caption2)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
        }
    }
}
