import Foundation

/// Yaklaşan yağış, Open-Meteo'nun saatlik tahmininden. İstenirse MET Norveç'in gördüğü yağış da eklenir.
public struct RainForecast: Codable, Equatable, Sendable {
    public struct Spell: Codable, Equatable, Sendable {
        public let start: Date
        public let end: Date
        public let isSnow: Bool
        /// En yüksek yağış olasılığı, yüzde.
        public let chance: Int
    }

    public struct Hour: Codable, Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        /// Yağış olasılığı, yüzde.
        public let chance: Int
    }

    public let spells: [Spell]
    /// Şu an süren yağış ve çisenti de içindedir.
    private let known: [Spell]
    /// İçinde bulunulan saatten başlayarak saat saat olasılık.
    public let hours: [Hour]

    /// Önümüzdeki altı saatin en yüksek yağış olasılığı.
    public var chance: Int? { hours.prefix(6).map(\.chance).max() }

    /// O an süren ya da ondan sonraki ilk yağış.
    public func spell(at date: Date) -> Spell? { known.first { $0.end > date } }

    /// "3 sa." veya "2 gün 4 sa." Bir saatten azı beşer dakika söylenir, tahmin saatliktir.
    public static func wait(from date: Date, to other: Date) -> String {
        let minutes = max(0, other.timeIntervalSince(date) / 60)
        if minutes < 58 { return tr("\(max(5, Int((minutes / 5).rounded(.up)) * 5)) dk") }
        let hours = Int((minutes / 60).rounded())
        guard hours >= 24 else { return tr("\(hours) sa.") }
        return hours % 24 == 0 ? tr("\(hours / 24) gün") : tr("\(hours / 24) gün \(hours % 24) sa.")
    }

    /// Konum onda bir dereceye (yaklaşık on kilometre) yuvarlanır. `length` kaç saatlik tahmin istendiğidir.
    public static func load(
        latitude: Double, longitude: Double, length: Int = 25, asksMET: Bool = false, http: any HTTPFetching, now: Date = .now
    ) async throws -> RainForecast {
        func rounded(_ degrees: Double) -> String { String((degrees * 10).rounded() / 10) }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)),
            URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "hourly", value: "precipitation,precipitation_probability,weather_code"),
            URLQueryItem(name: "forecast_hours", value: "\(length)"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        // MET Norveç cevap vermezse tahmin yalnızca Open-Meteo'dan gelir.
        async let other = asksMET ? try? WeatherProvider.metWetHours(latitude: latitude, longitude: longitude, http: http) : nil
        let data = try await http.data(for: HTTPRequest(url: parts.url!))
        return try RainForecast(data: data, otherWetHours: await other ?? [:], now: now)
    }

    /// `otherWetHours`: öbür kaynağın yağış gördüğü saatlerin bitişi ve yağışın kar olup olmadığı. Yalnızca kalan süreye girer.
    init(data: Data, otherWetHours: [Date: Bool] = [:], now: Date) throws {
        let hours = try JSONDecoder().decode(Answer.self, from: data).hourly
        let count = min(hours.time.count, hours.precipitation.count, hours.precipitation_probability.count, hours.weather_code.count)
        /// Bildirim yalnızca belirgin yağış içindir, kalan süre çisentiyi ve düşük olasılığı da sayar.
        func spells(rain: Double, chance least: Int, others: [Date: Bool] = [:]) -> [Spell] {
            var spells: [Spell] = []
            // Saatlerin yağışı bir önceki saatin toplamıdır, bu yüzden yağış o saatten bir saat önce başlar.
            var dryHours = 2
            for index in 0..<count {
                let chance = Int(hours.precipitation_probability[index] ?? 0)
                let other = others[Date(timeIntervalSince1970: hours.time[index])]
                guard (hours.precipitation[index] ?? 0) >= rain && chance >= least || other != nil else {
                    dryHours += 1
                    continue
                }
                let start = Date(timeIntervalSince1970: hours.time[index] - 3600)
                let end = Date(timeIntervalSince1970: hours.time[index])
                let isSnow = [71, 73, 75, 77, 85, 86].contains(hours.weather_code[index] ?? 0) || other == true
                if dryHours >= 2 || spells.isEmpty {
                    spells.append(Spell(start: start, end: end, isSnow: isSnow, chance: chance))
                } else if let last = spells.popLast() {
                    // Bir saatlik ara aynı yağış sayılır.
                    spells.append(Spell(start: last.start, end: end, isSnow: last.isSnow, chance: max(last.chance, chance)))
                }
                dryHours = 0
            }
            return spells
        }
        self.hours = (0..<count).compactMap { index in
            guard hours.time[index] > now.timeIntervalSince1970, let chance = hours.precipitation_probability[index] else { return nil }
            return Hour(start: Date(timeIntervalSince1970: hours.time[index] - 3600), chance: Int(chance))
        }
        // Şu an yağıyorsa haber vermenin anlamı yoktur.
        known = spells(rain: 0.1, chance: 20, others: otherWetHours)
        self.spells = spells(rain: 0.2, chance: 50).filter { $0.start > now }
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
