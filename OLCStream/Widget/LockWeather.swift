import AppIntents
import StreamCore
import SwiftUI

/// Hava widget'ının kilit ekranında ne yazacağı.
enum LockWeather: String, AppEnum {
    case range, sky, feelsLike, rain, wind, uv, sun, moon, air

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ne göstersin"
    static let caseDisplayRepresentations: [LockWeather: DisplayRepresentation] = [
        .range: "Sıcaklık, en yüksek ve en düşük", .sky: "Sıcaklık ve hava", .feelsLike: "Hissedilen sıcaklık",
        .rain: "Yağış olasılığı", .wind: "Rüzgâr", .uv: "UV", .sun: "Gün doğumu ve batımı", .moon: "Ay", .air: "Hava kalitesi",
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

    /// Seçilen bilgi gelmediyse boştur, yerine sıcaklık yazılır.
    init?(_ choice: LockWeather, entry: WeatherEntry) {
        guard let weather = entry.weather else { return nil }
        let details = entry.details
        switch choice {
        case .range:
            guard let day = details?.days.first else { return nil }
            let now = weather.temperatureText
            self.init(symbol: weather.symbol, text: "\(now) ↑\(Self.degrees(day.high)) ↓\(Self.degrees(day.low))", short: now, title: weather.summary)
        case .sky:
            self.init(weather)
        case .feelsLike:
            guard let feels = details?.feelsLike else { return nil }
            self.init(symbol: "thermometer.medium", text: "Hissedilen \(Self.degrees(feels))", short: Self.degrees(feels), title: weather.summary)
        case .rain:
            guard let chance = entry.rain?.chance else { return nil }
            self.init(symbol: "umbrella.fill", text: "Yağış %\(chance)", short: "%\(chance)", title: "Önümüzdeki 6 saat")
        case .wind:
            guard let wind = details?.wind ?? weather.wind else { return nil }
            let speed = Int(wind.rounded())
            let side = details?.direction.map { " " + Self.side($0) } ?? ""
            self.init(symbol: "wind", text: "\(speed) km/sa\(side)", short: "\(speed)", title: "Rüzgâr")
        case .uv:
            guard let uv = details?.uv else { return nil }
            let value = Int(uv.rounded())
            self.init(symbol: "sun.max.fill", text: "UV \(value) \(WeatherDetails.uvLevel(uv))", short: "\(value)", title: "UV")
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
