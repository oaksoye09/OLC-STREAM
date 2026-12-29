import Foundation

/// Bir yerin aylık ortalamaları, son beş tam yılın ölçümlerinden (Open-Meteo arşivi).
public struct Climate: Equatable, Sendable {
    public struct Month: Equatable, Sendable, Identifiable {
        public var id: Int { month }
        /// Ocak 1.
        public let month: Int
        public let high: Double
        public let low: Double
        /// Ayın toplam yağışı, milimetre.
        public let rain: Double
        /// Günde ortalama güneşli saat.
        public let sun: Double
    }

    public let months: [Month]
    /// Yerin saat dilimi, güneşin saatleri için.
    public let timeZone: TimeZone?

    public static func load(latitude: Double, longitude: Double, http: any HTTPFetching, now: Date = .now) async throws -> Climate {
        func rounded(_ degrees: Double) -> String { String((degrees * 10).rounded() / 10) }
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        var parts = URLComponents(string: "https://archive-api.open-meteo.com/v1/archive")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)), URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "start_date", value: "\(year - 5)-01-01"), URLQueryItem(name: "end_date", value: "\(year - 1)-12-31"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_sum,sunshine_duration"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return try Climate(data: await http.data(for: HTTPRequest(url: parts.url!)))
    }

    init(data: Data) throws {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let days = answer.daily
        timeZone = answer.timezone.flatMap { TimeZone(identifier: $0) }
        let count = [
            days.time.count, days.temperature_2m_max.count, days.temperature_2m_min.count, days.precipitation_sum.count, days.sunshine_duration.count,
        ].min() ?? 0
        // Günler "2024-03-15" biçimindedir.
        let byMonth = Dictionary(grouping: 0..<count) { Int(days.time[$0].dropFirst(5).prefix(2)) ?? 0 }
        months = (1...12).compactMap { month in
            guard let indices = byMonth[month] else { return nil }
            func average(_ list: [Double?]) -> Double? {
                let known = indices.compactMap { list[$0] }
                return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
            }
            guard let high = average(days.temperature_2m_max), let low = average(days.temperature_2m_min) else { return nil }
            let years = Set(indices.map { days.time[$0].prefix(4) }).count
            let rain = indices.compactMap { days.precipitation_sum[$0] }.reduce(0, +) / Double(max(1, years))
            return Month(month: month, high: high, low: low, rain: rain, sun: (average(days.sunshine_duration) ?? 0) / 3600)
        }
    }

    private struct Answer: Decodable {
        struct Days: Decodable {
            let time: [String]
            let temperature_2m_max, temperature_2m_min, precipitation_sum, sunshine_duration: [Double?]
        }
        let daily: Days
        let timezone: String?
    }
}
