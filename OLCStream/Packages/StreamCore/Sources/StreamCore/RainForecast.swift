import Foundation

/// Yaklaşan yağış, Open-Meteo'nun saatlik tahmininden.
public struct RainForecast: Equatable, Sendable {
    public struct Spell: Equatable, Sendable {
        public let start: Date
        public let isSnow: Bool
        /// En yüksek yağış olasılığı, yüzde.
        public let chance: Int
    }

    public struct Hour: Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        /// Yağış olasılığı, yüzde.
        public let chance: Int
    }

    public let spells: [Spell]
    /// İçinde bulunulan saatten başlayarak saat saat olasılık.
    public let hours: [Hour]

    /// Önümüzdeki altı saatin en yüksek yağış olasılığı.
    public var chance: Int? { hours.prefix(6).map(\.chance).max() }

    /// Konum onda bir dereceye (yaklaşık on kilometre) yuvarlanır.
    public static func load(latitude: Double, longitude: Double, http: any HTTPFetching, now: Date = .now) async throws -> RainForecast {
        func rounded(_ degrees: Double) -> String { String((degrees * 10).rounded() / 10) }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)),
            URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "hourly", value: "precipitation,precipitation_probability,weather_code"),
            URLQueryItem(name: "forecast_hours", value: "25"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return try RainForecast(data: await http.data(for: HTTPRequest(url: parts.url!)), now: now)
    }

    init(data: Data, now: Date) throws {
        let hours = try JSONDecoder().decode(Answer.self, from: data).hourly
        let count = min(hours.time.count, hours.precipitation.count, hours.precipitation_probability.count, hours.weather_code.count)
        var spells: [Spell] = []
        // Saatlerin yağışı bir önceki saatin toplamıdır, bu yüzden yağış o saatten bir saat önce başlar.
        var dryHours = 2
        for index in 0..<count {
            let chance = Int(hours.precipitation_probability[index] ?? 0)
            guard (hours.precipitation[index] ?? 0) >= 0.2, chance >= 50 else {
                dryHours += 1
                continue
            }
            let start = Date(timeIntervalSince1970: hours.time[index] - 3600)
            let isSnow = [71, 73, 75, 77, 85, 86].contains(hours.weather_code[index] ?? 0)
            if dryHours >= 2 || spells.isEmpty {
                spells.append(Spell(start: start, isSnow: isSnow, chance: chance))
            } else if let last = spells.popLast() {
                // Bir saatlik ara aynı yağış sayılır.
                spells.append(Spell(start: last.start, isSnow: last.isSnow, chance: max(last.chance, chance)))
            }
            dryHours = 0
        }
        self.hours = (0..<count).compactMap { index in
            guard hours.time[index] > now.timeIntervalSince1970, let chance = hours.precipitation_probability[index] else { return nil }
            return Hour(start: Date(timeIntervalSince1970: hours.time[index] - 3600), chance: Int(chance))
        }
        // Şu an yağıyorsa haber vermenin anlamı yoktur.
        self.spells = spells.filter { $0.start > now }
    }

    private struct Answer: Decodable {
        struct Hours: Decodable {
            let time: [Double]
            let precipitation: [Double?]
            let precipitation_probability: [Double?]
            let weather_code: [Int?]
        }
        let hourly: Hours
    }
}
