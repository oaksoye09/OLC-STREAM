import Foundation

/// Şehir listesindeki bir yerin şimdiki havası, günün en yükseği ve en düşüğü.
public struct PlaceWeather: Equatable, Sendable {
    public let weather: Weather
    public let high: Double?
    public let low: Double?

    /// Bütün yerler tek istekle sorulur, yanıt aynı sıradadır.
    public static func load(_ places: [(latitude: Double, longitude: Double)], http: any HTTPFetching) async throws -> [PlaceWeather] {
        guard !places.isEmpty else { return [] }
        func list(_ values: [Double]) -> String { values.map { String(($0 * 10).rounded() / 10) }.joined(separator: ",") }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: list(places.map(\.latitude))),
            URLQueryItem(name: "longitude", value: list(places.map(\.longitude))),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "1"), URLQueryItem(name: "timezone", value: "auto"),
        ]
        let answers = try read(await http.data(for: HTTPRequest(url: parts.url!)))
        guard answers.count == places.count else { throw URLError(.cannotParseResponse) }
        return answers
    }

    /// Tek yer sorulunca liste yerine nesne gelir.
    static func read(_ data: Data) throws -> [PlaceWeather] {
        let decoder = JSONDecoder()
        let answers = try (try? decoder.decode([Answer].self, from: data)) ?? [decoder.decode(Answer.self, from: data)]
        return answers.map { answer in
            let current = answer.current
            return PlaceWeather(
                weather: Weather(
                    temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day != 0, wind: current.wind_speed_10m),
                high: answer.daily.temperature_2m_max.first ?? nil, low: answer.daily.temperature_2m_min.first ?? nil)
        }
    }

    private struct Answer: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
            let wind_speed_10m: Double?
        }
        struct Days: Decodable { let temperature_2m_max, temperature_2m_min: [Double?] }
        let current: Current
        let daily: Days
    }
}

/// Günün neden daha sıcak ya da soğuk hissedildiği.
extension WeatherDetails {
    public var feelsReason: String? {
        guard let feelsLike, let temperature = hours.first?.weather.temperature else { return nil }
        let difference = feelsLike - temperature
        if difference <= -2 { return (wind ?? 0) >= 10 ? "Rüzgâr daha serin hissettiriyor" : "Olduğundan serin hissettiriyor" }
        if difference >= 2 { return (humidity ?? 0) >= 60 ? "Nem daha sıcak hissettiriyor" : "Olduğundan sıcak hissettiriyor" }
        return "Gerçek sıcaklığa yakın"
    }
}

extension MoonPhase {
    private static let month = 29.530588853

    /// Son yeni aydan beri geçen gün.
    static func age(at date: Date) -> Double {
        let days = (date.timeIntervalSince1970 - 947_182_440) / 86_400
        return days - (days / month).rounded(.down) * month
    }

    /// Ay yüzünün aydınlık bölümü, yüzde.
    public static func light(at date: Date) -> Int {
        Int(((1 - cos(2 * .pi * age(at: date) / month)) / 2 * 100).rounded())
    }

    /// Sıradaki dolunaya kalan gün. Ortalama ay süresinden, bir gün oynayabilir.
    public static func daysToFull(from date: Date) -> Int {
        let left = month / 2 - age(at: date)
        return Int((left < 0 ? left + month : left).rounded())
    }
}
