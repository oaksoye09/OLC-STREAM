import AppIntents
@preconcurrency import CoreLocation
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

/// Bulunulan veya yazılan yerin şimdiki havası.
struct WeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "hava", intent: WeatherChoice.self, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry).modifier(WeatherSky(weather: entry.weather))
        }
        .configurationDisplayName("Hava durumu")
        .description("Bulunduğun yerin havası. Başka bir yer yazmak için widget'a uzun bas.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct WeatherChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hava durumu"

    @Parameter(title: "Otomatik konum", default: true)
    var isAutomatic: Bool

    @Parameter(title: "İl veya ilçe")
    var place: String?

    static var parameterSummary: some ParameterSummary {
        When(\.$isAutomatic, .equalTo, true) {
            Summary { \.$isAutomatic }
        } otherwise: {
            Summary {
                \.$isAutomatic
                \.$place
            }
        }
    }
}

/// Telefonun yeri. Widget izin soramaz, uygulamada verilen izni kullanır.
@MainActor
private final class WidgetLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    static func current() async -> CLLocation? {
        await WidgetLocation().find()
    }

    private func find() async -> CLLocation? {
        guard manager.isAuthorizedForWidgetUpdates else { return nil }
        if let known = manager.location, -known.timestamp.timeIntervalSinceNow < 30 * 60 { return known }
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
        let timeout = Task {
            try? await Task.sleep(for: .seconds(8))
            finish(manager.location)
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.requestLocation()
        }
    }

    private func finish(_ location: CLLocation?) {
        waiting?.resume(returning: location)
        waiting = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        MainActor.assumeIsolated { finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { finish(nil) }
    }
}

struct WeatherEntry: TimelineEntry {
    let date: Date
    var place: String?
    var weather: Weather?
    var rain: RainForecast?
    var emptyText = "Uzun bas, Widget'ı Düzenle'den yerini yaz"
}

struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: WeatherChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: WeatherChoice, in context: Context) async -> Timeline<WeatherEntry> {
        Timeline(entries: [await entry(for: choice)], policy: .after(.now.addingTimeInterval(45 * 60)))
    }

    private func entry(for choice: WeatherChoice) async -> WeatherEntry {
        var entry = WeatherEntry(date: .now)
        if choice.isAutomatic {
            if let location = await WidgetLocation.current() {
                entry.place = await Self.district(at: location) ?? "Bulunduğun yer"
                await load(location, into: &entry)
                return entry
            }
            entry.emptyText = "Konum alınamadı. Uygulamada hava için konum izni ver"
        }
        // Konum alınamazsa daha önce yazılan yer gösterilir.
        guard let place = choice.place?.trimmingCharacters(in: .whitespaces), !place.isEmpty else { return entry }
        entry.place = place
        entry.emptyText = "Hava alınamadı"
        guard let location = try? await CLGeocoder().geocodeAddressString(place).first?.location else { return entry }
        await load(location, into: &entry)
        return entry
    }

    private func load(_ location: CLLocation, into entry: inout WeatherEntry) async {
        entry.weather = await WeatherProvider.current(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, chosen: nil, keys: [:],
            http: WidgetFetcher())?.weather
        if entry.weather == nil { entry.emptyText = "Hava alınamadı" }
        entry.rain = try? await RainForecast.load(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, http: WidgetFetcher())
    }

    /// Uygulamadaki gibi il yerine ilçe.
    private static func district(at location: CLLocation) async -> String? {
        let found = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let province = found?.administrativeArea
        return [found?.subAdministrativeArea, found?.locality, found?.subLocality].compactMap { $0 }.first { $0 != province } ?? province
    }
}

/// Havaya ve gündüz geceye göre değişen gökyüzü resmi (Tasarim/hava/sky.py üretir). Üstündeki yazı hep beyazdır.
private struct WeatherSky: ViewModifier {
    let weather: Weather?

    func body(content: Content) -> some View {
        if let weather {
            content
                .environment(\.colorScheme, .dark)
                .shadow(color: .black.opacity(0.45), radius: 3)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: Self.colors(of: weather), startPoint: .top, endPoint: .bottom)
                        .overlay(alignment: .top) {
                            if let picture = Self.picture(of: weather) {
                                // Güneş ve ay üsttedir, geniş boyda kırpılmasın.
                                GeometryReader { space in
                                    Image(uiImage: picture).resizable().scaledToFill()
                                        .frame(width: space.size.width, height: space.size.height, alignment: .top).clipped()
                                }
                            }
                        }
                        .accessibilityHidden(true)
                }
        } else {
            content.containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
    }

    private static func picture(of weather: Weather) -> UIImage? {
        let name =
            switch weather.code {
            case 0: "acik"
            case 1, 2: "parcali"
            case 45, 48: "sis"
            case 51...67, 80...82: "yagmur"
            case 71...77, 85, 86: "kar"
            case 95...99: "firtina"
            default: "bulutlu"
            }
        let file = name == "firtina" ? "hava-firtina" : "hava-\(name)-\(weather.isDay ? "gunduz" : "gece")"
        return Bundle.main.path(forResource: file, ofType: "jpg").flatMap(UIImage.init(contentsOfFile:))
    }

    private static func colors(of weather: Weather) -> [Color] {
        let (top, bottom): (UInt32, UInt32) =
            switch (weather.code, weather.isDay) {
            case (95...99, _): (0x2B2140, 0x5A4A7D)
            case (71...77, true), (85, true), (86, true): (0x4F7396, 0x6F8FAE)
            case (71...77, false), (85, false), (86, false): (0x25374D, 0x4A627C)
            case (51...67, true), (80...82, true): (0x2F4A63, 0x4F7189)
            case (51...67, false), (80...82, false): (0x15222F, 0x304659)
            case (45, _), (48, _): weather.isDay ? (0x5C6670, 0x7A838C) : (0x2A3037, 0x4A525B)
            case (0, true): (0x1565C0, 0x2F87D6)
            case (0, false): (0x0B1033, 0x2A2F6B)
            case (1...2, true): (0x2C6AA8, 0x5C86AB)
            case (1...2, false): (0x131A38, 0x3A4468)
            default: weather.isDay ? (0x4A5D73, 0x6E8093) : (0x1E2630, 0x3D4957)
            }
        return [color(top), color(bottom)]
    }

    private static func color(_ hex: UInt32) -> Color {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        return Color(red: red, green: green, blue: blue)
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
                    Text([entry.place ?? "Yerini yaz", rainText].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
        case .systemMedium, .systemLarge: wide
        default: small
        }
    }

    private var rainText: String? { entry.rain?.chance.map { "Yağış %\($0)" } }

    /// Saat saat yağış olasılığı.
    @ViewBuilder
    private var rainHours: some View {
        if let hours = entry.rain?.hours.prefix(6), !hours.isEmpty {
            HStack {
                Image(systemName: "umbrella.fill").accessibilityLabel("Yağış olasılığı")
                ForEach(hours) { hour in
                    VStack(spacing: 1) {
                        Text("%\(hour.chance)").fontWeight(.semibold)
                        Text(hour.start, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()).foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .font(.caption2)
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
                    Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.caption).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                HStack(spacing: 16) {
                    Text(weather.temperatureText).font(.system(size: isLarge ? 96 : 56, weight: .semibold))
                    if !isLarge { Text(weather.summary).font(.headline) }
                }
                if isLarge { Text(weather.summary).font(.title) }
                Spacer(minLength: 0)
                rainHours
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
                Spacer(minLength: 0)
                Text(weather.temperatureText).font(.system(size: 36, weight: .semibold))
                Text(weather.summary).font(.caption)
                Text(place).font(.caption).foregroundStyle(.white.opacity(0.85))
                if let rainText { Text(rainText).font(.caption.weight(.semibold)) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "cloud.sun").font(.title2)
                Text(entry.emptyText).font(.caption2)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
        }
    }
}
