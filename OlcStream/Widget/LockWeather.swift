import AppIntents
import StreamCore
import SwiftUI
import WidgetKit

/// Hava widget'ının kilit ekranında ne yazacağı.
enum LockWeather: String, AppEnum {
    case range, now, sky, feelsLike, rain, humidity, wind, uv, sun, moon, air

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ne göstersin"
    static let caseDisplayRepresentations: [LockWeather: DisplayRepresentation] = [
        .range: "Sıcaklık, en yüksek ve en düşük", .now: "Yalnızca şimdiki sıcaklık", .sky: "Sıcaklık ve hava", .feelsLike: "Hissedilen sıcaklık",
        .rain: "Yağış olasılığı", .humidity: "Nem", .wind: "Rüzgâr", .uv: "UV", .sun: "Gün doğumu ve batımı", .moon: "Ay", .air: "Hava kalitesi",
    ]
}

/// Kilit ekranına sığan kısa bilgi.
struct LockFact {
    let symbol: String
    /// Saatin üstündeki satırda ve dikdörtgende.
    let text: String
    /// Yuvarlakta.
    let short: String
    /// Dikdörtgende, yazının ne olduğu.
    let title: String
    /// Yuvarlakta sayının çevresindeki gösterge.
    var dial: Dial?

    struct Dial {
        let value: Double
        let range: ClosedRange<Double>
        /// Göstergenin iki ucunda en düşük ve en yüksek yazar.
        var showsEnds = false
    }

    /// Seçilen bilgi gelmediyse boştur, yerine sıcaklık yazılır.
    init?(_ choice: LockWeather, entry: WeatherEntry) {
        guard let weather = entry.weather else { return nil }
        let details = entry.details
        switch choice {
        case .range:
            guard let day = details?.days.first else { return nil }
            let now = weather.temperatureText
            self.init(symbol: weather.symbol, text: "\(now) ↑\(Self.degrees(day.high)) ↓\(Self.degrees(day.low))", short: now, title: weather.summary)
            let ends = min(day.low, weather.temperature)...max(day.high, weather.temperature)
            if ends.upperBound > ends.lowerBound { dial = Dial(value: weather.temperature, range: ends, showsEnds: true) }
        case .now:
            self.init(symbol: weather.symbol, text: weather.temperatureText, short: weather.temperatureText, title: weather.summary)
        case .sky:
            self.init(weather)
        case .feelsLike:
            guard let feels = details?.feelsLike else { return nil }
            self.init(symbol: "thermometer.medium", text: "Hissedilen \(Self.degrees(feels))", short: Self.degrees(feels), title: weather.summary)
        case .rain:
            guard let chance = entry.rain?.chance else { return nil }
            self.init(symbol: "umbrella.fill", text: "Yağış %\(chance)", short: "%\(chance)", title: "Önümüzdeki 6 saat")
            dial = Dial(value: Double(chance), range: 0...100)
        case .humidity:
            guard let humidity = details?.humidity else { return nil }
            self.init(symbol: "humidity.fill", text: "Nem %\(humidity)", short: "%\(humidity)", title: "Nem")
            dial = Dial(value: Double(humidity), range: 0...100)
        case .wind:
            guard let wind = details?.wind ?? weather.wind else { return nil }
            let speed = Int(wind.rounded())
            let side = details?.direction.map { " " + Self.side($0) } ?? ""
            self.init(symbol: "wind", text: "\(speed) km/sa\(side)", short: "\(speed)", title: "Rüzgâr")
        case .uv:
            guard let uv = details?.uv else { return nil }
            let value = Int(uv.rounded())
            self.init(symbol: "sun.max.fill", text: "UV \(value) \(WeatherDetails.uvLevel(uv))", short: "\(value)", title: "UV")
            dial = Dial(value: min(uv, 11), range: 0...11)
        case .sun:
            guard let details, let next = Self.nextSun(details, after: entry.date) else { return nil }
            let style = Date.FormatStyle(locale: Locale(identifier: "tr_TR"), timeZone: details.timeZone)
            let clock = next.date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            let name = next.isRise ? "Gün doğumu" : "Gün batımı"
            self.init(symbol: next.isRise ? "sunrise.fill" : "sunset.fill", text: "\(name) \(clock)", short: clock, title: "Güneş")
        case .moon:
            let moon = MoonPhase(at: entry.date)
            self.init(symbol: moon.symbol, text: moon.title, short: "%\(MoonPhase.light(at: entry.date))", title: "Ay")
        case .air:
            guard let value = details?.airQuality, let level = details?.airQualityLevel else { return nil }
            self.init(symbol: "aqi.medium", text: "Hava \(value) \(level)", short: "\(value)", title: "Hava kalitesi")
            dial = Dial(value: Double(min(value, 100)), range: 0...100)
        }
    }

    init(_ weather: Weather) {
        self.init(
            symbol: weather.symbol, text: "\(weather.temperatureText) \(weather.summary)", short: weather.temperatureText, title: "Şimdi")
    }

    private init(symbol: String, text: String, short: String, title: String) {
        self.symbol = symbol
        self.text = text
        self.short = short
        self.title = title
    }

    private static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    /// Rüzgârın estiği yönün kısaltması.
    private static func side(_ degrees: Double) -> String {
        let names = ["K", "KD", "D", "GD", "G", "GB", "B", "KB"]
        return names[((Int((degrees / 45).rounded()) % 8) + 8) % 8]
    }

    /// Sıradaki gün doğumu veya batımı.
    private static func nextSun(_ details: WeatherDetails, after now: Date) -> (date: Date, isRise: Bool)? {
        var times: [(date: Date, isRise: Bool)] = []
        for day in details.days.prefix(2) {
            if let rise = day.sunrise { times.append((date: rise, isRise: true)) }
            if let set = day.sunset { times.append((date: set, isRise: false)) }
        }
        return times.filter { $0.date > now }.min { $0.date < $1.date }
    }
}

/// Kilit ekranındaki yuvarlak: ölçüsü olanlar göstergeyle, öbürleri simge ve yazıyla.
struct LockCircle: View {
    let fact: LockFact?

    var body: some View {
        content
            .accessibilityElement()
            .accessibilityLabel(fact?.text ?? "Hava")
    }

    @ViewBuilder
    private var content: some View {
        if let fact, let dial = fact.dial {
            if dial.showsEnds {
                Gauge(value: dial.value, in: dial.range) {
                    Image(systemName: fact.symbol)
                } currentValueLabel: {
                    Text(fact.short)
                } minimumValueLabel: {
                    Text("\(Int(dial.range.lowerBound.rounded()))").lineLimit(1).minimumScaleFactor(0.5)
                } maximumValueLabel: {
                    Text("\(Int(dial.range.upperBound.rounded()))").lineLimit(1).minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Gauge(value: dial.value, in: dial.range) {
                    Image(systemName: fact.symbol)
                } currentValueLabel: {
                    Text(fact.short)
                }
                .gaugeStyle(.accessoryCircular)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: fact?.symbol ?? "cloud.sun")
                    Text(fact?.short ?? "–").font(.headline).minimumScaleFactor(0.6).lineLimit(1)
                }
                .padding(4)
            }
        }
    }
}

/// Kilit ekranında saatlik veya günlük tahmin.
enum LockForecast: String, AppEnum {
    case hourly, daily

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tahmin"
    static let caseDisplayRepresentations: [LockForecast: DisplayRepresentation] = [.hourly: "Saatlik", .daily: "5 günlük"]
}

/// Kilit ekranı için, günün en yüksek ve en düşüğü olmadan yalnızca şimdiki sıcaklık.
struct NowTemperatureWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "havaYalnizSimdi", intent: NowTemperatureChoice.self, provider: NowTemperatureProvider()) { entry in
            WeatherWidgetView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName("Şimdiki sıcaklık")
        .description("En yüksek ve en düşük yazmadan, yalnızca şimdiki sıcaklık.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NowTemperatureChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Şimdiki sıcaklık"

    @Parameter(title: "Konum")
    var location: WeatherPlace?
}

struct NowTemperatureProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: NowTemperatureChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: NowTemperatureChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.weather == nil ? 10 * 60 : 30 * 60)))
    }

    private func entry(for choice: NowTemperatureChoice) async -> WeatherEntry {
        var weather = WeatherChoice()
        weather.location = choice.location
        weather.lock = .now
        return await WeatherWidgetProvider().entry(for: weather)
    }
}
