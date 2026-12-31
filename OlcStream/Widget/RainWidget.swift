import AppIntents
import StreamCore
import SwiftUI
import WidgetKit

/// Yağmura kaç gün, kaç saat kaldığı. Kilit ekranında saatin üstüne de konur.
struct RainWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "yagmur", intent: RainChoice.self, provider: RainWidgetProvider()) { entry in
            RainWidgetView(entry: entry)
                .modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName("Yağmura kalan süre")
        .description("Yağmura veya kara kaç gün, kaç saat kaldığını ve olasılığını gösterir. Kilit ekranında saatin üstüne de konur.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular, .systemSmall])
    }
}

struct RainChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Yağmura kalan süre"

    @Parameter(title: "Konum")
    var location: WeatherPlace?

    @Parameter(title: "Arka plan", default: .sky)
    var background: WeatherBackground

    /// Kilit ekranında zemini iPhone çizer, orada arka plan sorulmaz.
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemSmall) {
            Summary {
                \.$location
                \.$background
            }
        } otherwise: {
            Summary {
                \.$location
            }
        }
    }
}

private struct RainWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: RainChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    /// Kalan süre widget yeniden sorulmadan da ilerlesin diye önümüzdeki saatler baştan hazırlanır.
    func timeline(for choice: RainChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        let now = Date.now
        let entries = stride(from: 0, to: 4 * 60, by: 10).map { minutes in
            var later = entry
            later.date = now.addingTimeInterval(Double(minutes) * 60)
            return later
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval((entry.rain == nil ? 15 : 45) * 60)))
    }

    private func entry(for choice: RainChoice) async -> WeatherEntry {
        var weather = WeatherChoice()
        weather.location = choice.location
        weather.background = choice.background
        return await WeatherWidgetProvider().entry(for: weather)
    }
}

private struct RainWidgetView: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family

    private var spell: RainForecast.Spell? { entry.rain?.spell(at: entry.date) }
    /// Tahminin de bildiği, bitişi belli yağış.
    private var isKnownWet: Bool { spell.map { $0.start <= entry.date } ?? false }
    private var isWet: Bool { isKnownWet || entry.wetUntil.map { $0 > entry.date } ?? false }
    private var isSnow: Bool {
        if isWet, !isKnownWet { return entry.weather.map { (71...77).contains($0.code) || [85, 86].contains($0.code) } ?? false }
        return spell?.isSnow == true
    }
    private var name: String { isSnow ? "Kar" : "Yağmur" }

    private var symbol: String {
        guard isWet || entry.rain != nil else { return "umbrella" }
        guard isWet || spell != nil else { return "sun.max.fill" }
        return isSnow ? "cloud.snow.fill" : "cloud.rain.fill"
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(inline, systemImage: symbol)
        case .accessoryRectangular:
            HStack {
                Image(systemName: symbol).font(.title2)
                VStack(alignment: .leading) {
                    Text(title)
                    Text(value).font(.headline)
                    if let note { Text(note).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label(entry.place ?? "Yağmur", systemImage: symbol).font(.footnote.weight(.semibold))
                Spacer(minLength: 0)
                Text(title).font(.subheadline)
                Text(value).font(.title2.bold())
                if let note { Text(note).font(.footnote) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(entry.weather == nil || entry.background == .system ? Color.primary : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// Saatin üstünde yer dardır, simge yağmuru zaten anlatır.
    private var inline: String {
        if isWet, !isKnownWet { return "Şu an yağıyor" }
        guard entry.rain != nil else { return "Hava alınamadı" }
        guard let spell else { return "Yağış beklenmiyor" }
        if isWet { return "\(RainForecast.wait(from: entry.date, to: spell.end)) sonra diner" }
        let wait = RainForecast.wait(from: entry.date, to: spell.start)
        return spell.chance >= 10 ? "\(wait) içinde %\(spell.chance)" : "\(wait) içinde yağış"
    }

    private var title: String {
        if isWet, !isKnownWet { return name }
        guard entry.rain != nil else { return "Yağmur" }
        guard spell != nil else { return "7 gün boyunca" }
        return isWet ? "\(name) yağıyor" : spell?.isSnow == true ? "Kara kalan" : "Yağmura kalan"
    }

    private var value: String {
        if isWet, !isKnownWet { return "Şu an yağıyor" }
        guard entry.rain != nil else { return "Hava alınamadı" }
        guard let spell else { return "Yağış beklenmiyor" }
        let wait = RainForecast.wait(from: entry.date, to: isWet ? spell.end : spell.start)
        return isWet ? "\(wait) sonra diner" : wait
    }

    private var note: String? {
        guard let spell, isKnownWet || !isWet else { return nil }
        if isWet { return spell.chance >= 10 ? "Olasılık %\(spell.chance)" : nil }
        let style = Date.FormatStyle(locale: Locale(identifier: "tr_TR"), timeZone: entry.details?.timeZone ?? .current)
        let start = spell.start.formatted(style.weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        return spell.chance >= 10 ? "\(start) · %\(spell.chance)" : start
    }
}
