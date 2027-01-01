import AppIntents
import CoreLocation
import StreamCore
import SwiftUI
import WidgetKit

/// Bir bundle'a en çok 10 widget sığar, hava bu yüzden ikiye bölündü. Önce Apple'ın Hava Durumu'ndaki düzenler.
struct WeatherWidgets: WidgetBundle {
    var body: some Widget {
        // Şimdiki hava
        WeatherWidget()
        NowTemperatureWidget()
        CurrentWeatherWidget()
        WeatherFactsWidget()
        // Tahmin
        WeatherOverviewWidget()
        ForecastWidget()
        HourLineWidget()
        HourDetailsWidget()
        DayLineWidget()
        DayListWidget()
    }
}

struct MoreWeatherWidgets: WidgetBundle {
    var body: some Widget {
        // Yağış ve fırtına
        RainWidget()
        RadarWidget()
        StormWidget()
        // Güneş, ay ve deniz
        SunWidget()
        MoonWidget()
        TideWidget()
    }
}

/// Yalnızca yeri ve görünüşü seçilen hava widget'larının ortak ayarı.
struct SkyChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hava"

    @Parameter(title: "Konum")
    var location: WeatherPlace?

    @Parameter(title: "Arka plan", default: .dynamic)
    var background: WeatherBackground

    @Parameter(title: "Simge stili", default: .standard)
    var symbols: WeatherSymbols
}

struct SkyProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: SkyChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: SkyChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.weather == nil ? 10 * 60 : 30 * 60)))
    }

    private func entry(for choice: SkyChoice) async -> WeatherEntry {
        var weather = WeatherChoice()
        weather.location = choice.location
        weather.background = choice.background
        weather.symbols = choice.symbols
        return await WeatherWidgetProvider().entry(for: weather)
    }
}

// MARK: - Ortak parçalar

extension WeatherEntry {
    /// Sistem zemini açık renk olabilir, öbürlerinde yazı beyazdır.
    var ink: Color { background == .system ? .primary : .white }

    var isColored: Bool { background == .standard || (symbols == .standard && background != .system) }

    /// Varsayılan zeminde gündüz sıcaklıkları sarıdır.
    func sunColor(_ isDay: Bool) -> Color? { background == .standard && isDay ? .yellow : nil }

    func symbol(_ name: String) -> String {
        symbols == .outlined ? name.replacingOccurrences(of: ".fill", with: "") : name
    }

    var style: Date.FormatStyle { Date.FormatStyle(locale: Locale(identifier: "tr_TR"), timeZone: details?.timeZone ?? .current) }

    func clock(_ date: Date) -> String {
        date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    func dayName(_ day: WeatherDetails.Day) -> String { day.start.formatted(style.weekday(.abbreviated)) }

    var windText: String? {
        (details?.wind ?? weather?.wind).map { "\(Int($0.rounded())) km/sa" }
    }

    struct Moment: Identifiable {
        var id: Date { date }
        let date: Date
        let label: String
        let symbol: String
        let temperature: Double
        /// Gün doğumu ve batımında boştur.
        var hour: WeatherDetails.Hour?
    }

    /// Saatler, aralarına giren gün doğumu ve batımıyla.
    func moments(_ count: Int, startsNow: Bool) -> [Moment] {
        guard let details else { return [] }
        let suns = details.days.prefix(3).flatMap { day -> [(Date, String)] in
            [day.sunrise.map { ($0, "sunrise.fill") }, day.sunset.map { ($0, "sunset.fill") }].compactMap { $0 }
        }
        var result: [Moment] = []
        for (index, hour) in details.hours.enumerated() where result.count < count {
            let label = index == 0 && startsNow ? "Şimdi" : hour.start.formatted(style.hour(.twoDigits(amPM: .omitted)))
            result.append(Moment(date: hour.start, label: label, symbol: hour.weather.symbol, temperature: hour.weather.temperature, hour: hour))
            guard index + 1 < details.hours.count else { continue }
            let next = details.hours[index + 1]
            for sun in suns where sun.0 > max(hour.start, date) && sun.0 < next.start {
                let part = sun.0.timeIntervalSince(hour.start) / next.start.timeIntervalSince(hour.start)
                let temperature = hour.weather.temperature + (next.weather.temperature - hour.weather.temperature) * part
                result.append(Moment(date: sun.0, label: clock(sun.0), symbol: sun.1, temperature: temperature))
            }
        }
        return Array(result.prefix(count))
    }
}

func degreeText(_ value: Double) -> String { "\(Int(value.rounded()))°" }

/// Yerin adı, telefonun konumuysa yanında oku.
struct SkyPlace: View {
    let entry: WeatherEntry

    var body: some View {
        HStack(spacing: 3) {
            Text(entry.place ?? "")
            if entry.isHere { Image(systemName: "location.fill").imageScale(.small).accessibilityLabel("Mevcut konum") }
        }
    }
}

/// Günün en yükseği ve en düşüğü.
struct SkyRange: View {
    let entry: WeatherEntry

    var body: some View {
        if let today = entry.details?.days.first {
            Text("↑\(degreeText(today.high)) ↓\(degreeText(today.low))")
                .accessibilityLabel("En yüksek \(Int(today.high.rounded())), en düşük \(Int(today.low.rounded())) derece")
        }
    }
}

struct SkySymbol: View {
    let name: String
    let entry: WeatherEntry

    var body: some View {
        Image(systemName: entry.symbol(name))
            .symbolRenderingMode(entry.isColored ? .multicolor : .monochrome)
            .accessibilityHidden(true)
    }
}

/// Hava geldiyse içerik, gelmediyse nedeni.
struct SkyFrame<Content: View>: View {
    let entry: WeatherEntry
    var needsDetails = true
    @ViewBuilder let content: (Weather) -> Content

    var body: some View {
        Group {
            if let weather = entry.weather, !needsDetails || entry.details != nil {
                content(weather)
                    .foregroundStyle(entry.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SkyEmpty(symbol: "cloud.sun", text: entry.weather == nil ? entry.emptyText : "Tahmin alınamadı")
            }
        }
        .modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
        .widgetURL(URL(string: "olcstream://sayfa/hava"))
    }
}

struct SkyEmpty: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2)
            Text(text).font(.caption2)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Apple'ın düzenleri

struct WeatherOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaGenel", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry) { WeatherOverview(entry: entry, weather: $0) }
        }
        .configurationDisplayName("Hava tahmini")
        .description("Şimdiki hava ve önümüzdeki saatler. Büyük boyda sonraki beş gün de görünür.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct WeatherOverview: View {
    let entry: WeatherEntry
    let weather: Weather
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(spacing: family == .systemLarge ? 10 : 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    SkyPlace(entry: entry).font(.subheadline.weight(.semibold))
                    Text(weather.temperatureText).font(.system(size: 36, weight: .light))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    SkySymbol(name: weather.symbol, entry: entry).font(.footnote)
                    Text(weather.summary).font(.caption.weight(.medium))
                    SkyRange(entry: entry).font(.caption.weight(.medium))
                }
            }
            if family == .systemLarge { Divider().overlay(entry.ink.opacity(0.3)) }
            HStack(spacing: 0) {
                ForEach(entry.moments(6, startsNow: false)) { moment in
                    VStack(spacing: 5) {
                        Text(moment.label).font(.caption2.weight(.medium)).opacity(0.75)
                        SkySymbol(name: moment.symbol, entry: entry).font(.callout).frame(height: 18)
                        Text(degreeText(moment.temperature)).font(.footnote.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            if family == .systemLarge {
                Divider().overlay(entry.ink.opacity(0.3))
                week
            }
        }
    }

    private var week: some View {
        let days = Array(entry.details?.days.dropFirst().prefix(5) ?? [])
        let low = days.map(\.low).min() ?? 0
        let high = max(days.map(\.high).max() ?? 1, low + 1)
        return VStack(spacing: 0) {
            ForEach(days) { day in
                HStack(spacing: 8) {
                    Text(entry.dayName(day)).frame(width: 36, alignment: .leading)
                    SkySymbol(name: day.weather.symbol, entry: entry).frame(width: 30)
                    Text(degreeText(day.low)).opacity(0.65).frame(width: 34, alignment: .trailing)
                    RangeBar(low: (day.low - low) / (high - low), high: (day.high - low) / (high - low))
                    Text(degreeText(day.high)).frame(width: 34, alignment: .trailing)
                }
                .font(.footnote.weight(.semibold))
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Haftanın sıcaklık aralığında o günün yeri.
private struct RangeBar: View {
    let low: Double
    let high: Double

    var body: some View {
        GeometryReader { space in
            let start = space.size.width * low
            Capsule().fill(.black.opacity(0.18))
            Capsule()
                .fill(LinearGradient(colors: [.cyan, .green, .yellow], startPoint: .leading, endPoint: .trailing))
                .mask(alignment: .leading) {
                    Capsule().frame(width: max(4, space.size.width * (high - low))).offset(x: min(start, space.size.width - 4))
                }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct WeatherFactsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaAyrinti", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry) { WeatherFacts(entry: entry, weather: $0) }
        }
        .configurationDisplayName("Hava ayrıntıları")
        .description("Sıcaklık, yağış olasılığı ve rüzgâr.")
        .supportedFamilies([.systemSmall])
    }
}

private struct WeatherFacts: View {
    let entry: WeatherEntry
    let weather: Weather

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SkyPlace(entry: entry).font(.subheadline.weight(.semibold))
            HStack {
                Text(weather.temperatureText).font(.system(size: 34, weight: .light))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    SkySymbol(name: weather.symbol, entry: entry).font(.callout)
                    SkyRange(entry: entry).font(.caption2.weight(.medium))
                }
            }
            Spacer(minLength: 0)
            if let chance = entry.rain?.chance { fact("Yağış", "6 saat içinde %\(chance)") }
            if let wind = entry.windText { fact("Rüzgâr", wind) }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.caption2.weight(.medium)).opacity(0.7)
            Text(value).font(.footnote.weight(.semibold))
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }
}

struct DayListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaGunler", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry) { DayList(entry: entry, weather: $0) }
        }
        .configurationDisplayName("Gün listesi")
        .description("Şimdiki sıcaklık ve sonraki dört gün.")
        .supportedFamilies([.systemSmall])
    }
}

private struct DayList: View {
    let entry: WeatherEntry
    let weather: Weather

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SkyPlace(entry: entry).font(.subheadline.weight(.semibold))
            HStack(alignment: .firstTextBaseline) {
                Text(weather.temperatureText).font(.title2.weight(.light))
                Spacer()
                SkyRange(entry: entry).font(.caption2.weight(.medium))
            }
            ForEach(Array(entry.details?.days.dropFirst().prefix(4) ?? [])) { day in
                HStack(spacing: 4) {
                    Text(entry.dayName(day)).frame(width: 30, alignment: .leading)
                    SkySymbol(name: day.weather.symbol, entry: entry).frame(maxWidth: .infinity)
                    Text(degreeText(day.low)).opacity(0.65).frame(width: 28, alignment: .trailing)
                    Text(degreeText(day.high)).frame(width: 28, alignment: .trailing)
                }
                .font(.caption.weight(.semibold))
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Mercury'nin düzenleri

struct CurrentWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaSimdi", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry, needsDetails: false) { CurrentWeather(entry: entry, weather: $0) }
        }
        .configurationDisplayName("Mevcut hava")
        .description("Büyük yazıyla sıcaklık ve hava.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct CurrentWeather: View {
    let entry: WeatherEntry
    let weather: Weather
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .systemSmall {
            VStack(spacing: 2) {
                SkyPlace(entry: entry).font(.footnote.weight(.semibold))
                Text(weather.temperatureText).font(.system(size: 54, weight: .bold, design: .rounded))
                Text(weather.summary).font(.subheadline.weight(.medium))
                SkyRange(entry: entry).font(.footnote.weight(.medium)).opacity(0.85)
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    SkyPlace(entry: entry).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    SkySymbol(name: weather.symbol, entry: entry).font(.title)
                    Text(weather.summary).font(.headline)
                    if let wind = entry.windText { Label(wind, systemImage: "wind").font(.footnote.weight(.medium)).opacity(0.85) }
                }
                Spacer()
                VStack(spacing: 0) {
                    Text(weather.temperatureText).font(.system(size: 68, weight: .bold, design: .rounded))
                    SkyRange(entry: entry).font(.subheadline.weight(.medium)).opacity(0.85)
                }
            }
        }
    }
}

struct HourLineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaSaatlik", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry) { _ in HourLine(entry: entry) }
        }
        .configurationDisplayName("Saatlik tahmin")
        .description("Önümüzdeki saatlerin sıcaklık çizgisi.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DayLineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaGunluk", intent: SkyChoice.self, provider: SkyProvider()) { entry in
            SkyFrame(entry: entry) { _ in
                VStack(spacing: 4) {
                    SkyHeader(entry: entry)
                    DayLines(entry: entry)
                }
            }
        }
        .configurationDisplayName("Günlük tahmin")
        .description("Önümüzdeki günlerin en yüksek ve en düşük sıcaklık çizgileri.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HourDetailsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaSaatlikAyrinti", intent: HourDetailsChoice.self, provider: HourDetailsProvider()) { entry in
            SkyFrame(entry: entry) { _ in HourLine(entry: entry, extra: entry.extra) }
        }
        .configurationDisplayName("Saatlik tahmin ve ayrıntı")
        .description("Sıcaklık çizgisinin altında UV, yağış veya rüzgâr. Hangisi olacağını ayarından seçersin.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

enum WeatherExtra: String, AppEnum {
    case uv, rain, wind

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ayrıntı"
    static let caseDisplayRepresentations: [WeatherExtra: DisplayRepresentation] = [
        .uv: "UV", .rain: "Yağış olasılığı", .wind: "Rüzgâr ve hamlesi",
    ]
}

struct HourDetailsChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Saatlik tahmin ve ayrıntı"

    @Parameter(title: "Konum")
    var location: WeatherPlace?

    @Parameter(title: "Ayrıntı", default: .uv)
    var extra: WeatherExtra

    @Parameter(title: "Arka plan", default: .dynamic)
    var background: WeatherBackground

    @Parameter(title: "Simge stili", default: .standard)
    var symbols: WeatherSymbols
}

struct HourDetailsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: HourDetailsChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: HourDetailsChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.weather == nil ? 10 * 60 : 30 * 60)))
    }

    private func entry(for choice: HourDetailsChoice) async -> WeatherEntry {
        var weather = WeatherChoice()
        weather.location = choice.location
        weather.background = choice.background
        weather.symbols = choice.symbols
        var entry = await WeatherWidgetProvider().entry(for: weather)
        entry.extra = choice.extra
        return entry
    }
}

/// Üst satır: hava, günün aralığı, geniş boyda yerin adı.
private struct SkyHeader: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        HStack(spacing: 6) {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 0) {
                    SkyPlace(entry: entry)
                    SkyRange(entry: entry)
                }
                Spacer(minLength: 0)
            } else {
                Text(entry.weather?.summary ?? "").foregroundStyle(entry.sunColor(true) ?? entry.ink)
                SkyRange(entry: entry)
                Spacer(minLength: 0)
                SkyPlace(entry: entry)
            }
        }
        .font(.caption.weight(.semibold))
    }
}

private struct HourLine: View {
    let entry: WeatherEntry
    var extra: WeatherExtra?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let moments = entry.moments(family == .systemSmall ? 4 : 8, startsNow: true)
        VStack(spacing: 4) {
            SkyHeader(entry: entry)
            TemperatureLine(
                points: moments.map {
                    TemperatureLine.Point(
                        temperature: $0.temperature, symbol: entry.symbol($0.symbol), color: entry.sunColor($0.hour?.weather.isDay ?? true))
                },
                fontSize: family == .systemLarge ? 15 : 13, isColored: entry.isColored)
            if let extra { row(moments, extra) }
            SkyLabels(texts: moments.map(\.label))
            if family == .systemLarge {
                Divider().overlay(entry.ink.opacity(0.3)).padding(.vertical, 4)
                DayLines(entry: entry)
            }
        }
    }

    private func row(_ moments: [WeatherEntry.Moment], _ extra: WeatherExtra) -> some View {
        VStack(spacing: 2) {
            if family == .systemLarge { Text(title(extra)).font(.caption2.weight(.semibold)).opacity(0.75) }
            HStack(spacing: 0) {
                ForEach(moments) { moment in
                    Text(moment.hour.flatMap { value(extra, $0) } ?? " ")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .lineLimit(extra == .wind && family == .systemSmall ? 2 : 1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background { if moment.hour != nil { RoundedRectangle(cornerRadius: 9).fill(entry.ink.opacity(0.2)) } }
                        .padding(.horizontal, 1)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title(extra))
    }

    private func title(_ extra: WeatherExtra) -> String {
        switch extra {
        case .uv: "UV"
        case .rain: "Yağış olasılığı"
        case .wind: "Rüzgâr ve hamlesi, km/sa"
        }
    }

    private func value(_ extra: WeatherExtra, _ hour: WeatherDetails.Hour) -> String? {
        switch extra {
        case .uv: return hour.uv.map { "\(Int($0.rounded()))" }
        case .rain: return hour.chance.map { "%\($0)" }
        case .wind:
            let numbers = [hour.weather.wind, hour.gust].compactMap { $0.map { "\(Int($0.rounded()))" } }
            return numbers.isEmpty ? nil : numbers.joined(separator: family == .systemSmall ? "\n" : "/")
        }
    }
}

/// Üstte gündüz, altta gece sıcaklıkları.
private struct DayLines: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let days = Array(entry.details?.days.prefix(family == .systemSmall ? 4 : 7) ?? [])
        let size: CGFloat = family == .systemLarge ? 14 : 11
        VStack(spacing: 0) {
            TemperatureLine(
                points: days.map { TemperatureLine.Point(temperature: $0.high, symbol: entry.symbol($0.weather.symbol), color: entry.sunColor(true)) },
                fontSize: size, isColored: entry.isColored)
            TemperatureLine(points: days.map(night), fontSize: size, isTextBelow: true, isColored: entry.isColored).opacity(0.85)
        }
        SkyLabels(texts: days.enumerated().map { index, day in index == 0 ? "Bugün" : entry.dayName(day) })
    }

    private func night(_ day: WeatherDetails.Day) -> TemperatureLine.Point {
        let weather = Weather(temperature: day.low, code: day.code, isDay: false)
        return TemperatureLine.Point(temperature: day.low, symbol: entry.symbol(weather.symbol))
    }
}

private struct SkyLabels: View {
    let texts: [String]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                Text(text).fontWeight(index == 0 ? .bold : .regular).frame(maxWidth: .infinity)
            }
        }
        .font(.caption2)
        .opacity(0.85)
    }
}
