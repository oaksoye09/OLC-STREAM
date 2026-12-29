import Foundation

/// Foreca'nın saatlik, günlük ve dakikalık tahmini. Anahtar yalnızca istek başlığında gider.
struct ForecaForecast: Sendable {
    struct Step: Decodable, Sendable {
        let time: String
        let symbol: String
        let temperature: Double
        let feelsLikeTemp, windSpeed, windGust, windDir, relHumidity, dewPoint: Double?
        let precipProb, precipAccum, cloudiness, uvIndex, pressure, visibility: Double?

        /// "2021-12-20T13:00+04:00", saniyesiz yazılır.
        var date: Date? { ForecaForecast.date(time) }
    }

    struct Day: Decodable, Sendable {
        let date: String
        let symbol: String
        let maxTemp, minTemp: Double
        let maxFeelsLikeTemp, minFeelsLikeTemp, precipProb, precipAccum, maxWindGust, uvIndex: Double?
        let sunriseEpoch, sunsetEpoch: Double?
    }

    struct Minute: Decodable, Sendable {
        let time: String
        let precipRate: Double
    }

    private struct Answer<Element: Decodable>: Decodable { let forecast: [Element] }

    let hours: [Step]
    let days: [Day]
    /// Gelmeyebilir.
    let minutes: [Minute]

    static func load(place: String, key: String, http: any HTTPFetching) async throws -> ForecaForecast {
        func fetch<Element: Decodable & Sendable>(_ path: String, _ items: [String: String]) async throws -> [Element] {
            var parts = URLComponents(string: "https://weatherapi.foreca.net/api/v1/forecast/\(path)/\(place)")!
            parts.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            let request = HTTPRequest(url: parts.url!, headers: ["Authorization": "Bearer \(key)"])
            return try JSONDecoder().decode(Answer<Element>.self, from: await http.data(for: request)).forecast
        }
        let units = ["dataset": "full", "rounding": "0", "tempunit": "C", "windunit": "KMH"]
        async let hours: [Step] = fetch("hourly", units.merging(["periods": "26"]) { $1 })
        async let days: [Day] = fetch("daily", units.merging(["periods": "10"]) { $1 })
        async let minutes: [Minute]? = try? fetch("minutely", ["periods": "60"])
        return try await ForecaForecast(hours: hours, days: days, minutes: minutes ?? [])
    }

    static func date(_ text: String) -> Date? {
        guard text.count > 16 else { return nil }
        let full = text.dropFirst(16).hasPrefix(":") ? text : text.prefix(16) + ":00" + text.dropFirst(16)
        return try? Date(String(full), strategy: .iso8601)
    }
}

extension WeatherDetails {
    init?(foreca: ForecaForecast, timeZone: TimeZone, now: Date) {
        let steps = foreca.hours.compactMap { step in step.date.map { (date: $0, step: step) } }
            .filter { $0.date > now.addingTimeInterval(-60 * 60) }
        guard let first = steps.first?.step, !foreca.days.isEmpty else { return nil }
        func whole(_ value: Double?) -> Int? { value.map { Int($0.rounded()) } }
        func weather(_ symbol: String, _ temperature: Double, wind: Double? = nil) -> Weather {
            Weather(
                temperature: temperature, code: WeatherProvider.code(foreca: symbol), isDay: !symbol.hasPrefix("n"), wind: wind)
        }
        feelsLike = first.feelsLikeTemp
        humidity = whole(first.relHumidity)
        wind = first.windSpeed
        gust = first.windGust
        direction = first.windDir
        pressure = whole(first.pressure)
        visibility = first.visibility.map { $0 / 1000 }
        uv = first.uvIndex
        clouds = whole(first.cloudiness)
        dewPoint = first.dewPoint
        self.timeZone = timeZone
        providers = [.foreca]
        hours = steps.indices.prefix(25).map { index in
            let step = steps[index].step
            // Yağış, yazan saatte biten bir saat içindir.
            let next = steps.indices.contains(index + 1) ? steps[index + 1].step : nil
            return Hour(
                start: steps[index].date, weather: weather(step.symbol, step.temperature, wind: step.windSpeed),
                chance: whole(next?.precipProb), gust: step.windGust, feelsLike: step.feelsLikeTemp, uv: step.uvIndex,
                rain: next?.precipAccum)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        days = foreca.days.compactMap { day in
            let parts = day.date.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { return nil }
            return Day(
                start: start, code: WeatherProvider.code(foreca: day.symbol), high: day.maxTemp, low: day.minTemp,
                feelsHigh: day.maxFeelsLikeTemp, feelsLow: day.minFeelsLikeTemp, chance: whole(day.precipProb),
                rain: day.precipAccum, gust: day.maxWindGust, uv: day.uvIndex,
                sunrise: day.sunriseEpoch.map { Date(timeIntervalSince1970: $0) },
                sunset: day.sunsetEpoch.map { Date(timeIntervalSince1970: $0) })
        }
        rainRates = foreca.minutes.map(\.precipRate)
    }
}
