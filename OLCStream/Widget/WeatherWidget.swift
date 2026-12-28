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
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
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
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            if let weather = entry.weather { Label("\(weather.temperatureText) \(weather.summary)", systemImage: weather.symbol) } else { Text("Hava") }
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: entry.weather?.symbol ?? "cloud.sun")
                Text(entry.weather?.temperatureText ?? "–").font(.headline)
            }
        case .accessoryRectangular:
            HStack {
                Image(systemName: entry.weather?.symbol ?? "cloud.sun").font(.title2)
                VStack(alignment: .leading) {
                    Text([entry.weather?.temperatureText, entry.weather?.summary].compactMap { $0 }.joined(separator: " ")).font(.headline)
                    Text(entry.place ?? "Yerini yaz").foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
        case .systemMedium, .systemLarge: wide
        default: small
        }
    }

    @ViewBuilder
    private var wide: some View {
        if let weather = entry.weather, let place = entry.place {
            let isLarge = family == .systemLarge
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(place).font(isLarge ? .title2 : .headline)
                    Spacer(minLength: 0)
                    Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 16) {
                    Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: isLarge ? 110 : 52))
                    Text(weather.temperatureText).font(.system(size: isLarge ? 96 : 56, weight: .semibold))
                    if !isLarge { Text(weather.summary).font(.headline) }
                }
                if isLarge { Text(weather.summary).font(.title) }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            small
        }
    }

    @ViewBuilder
    private var small: some View {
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
