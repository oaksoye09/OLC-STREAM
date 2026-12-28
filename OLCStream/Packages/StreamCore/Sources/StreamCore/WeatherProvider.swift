import Foundation

/// Hava durumunu veren servisler.
public enum WeatherProvider: String, CaseIterable, Identifiable, Sendable {
    case openMeteo
    case metNorway
    case openWeather
    case foreca

    public struct Report: Equatable, Sendable {
        public let provider: WeatherProvider
        public let weather: Weather
    }

    public var id: Self { self }

    public var name: String {
        switch self {
        case .openMeteo: "Open-Meteo"
        case .metNorway: "MET Norveç"
        case .openWeather: "OpenWeather"
        case .foreca: "Foreca"
        }
    }

    /// Kullanıcının kendi ücretsiz anahtarını ister.
    public var needsKey: Bool { self == .openWeather || self == .foreca }

    /// `chosen` boşsa bütün kaynaklara sorar ve sıcaklığı ortada kalanı alır. İki yanıt varsa sıradaki ilk kaynak seçilir.
    /// Konum onda bir dereceye (yaklaşık on kilometre) yuvarlanır, tam yer gönderilmez.
    public static func current(
        latitude: Double, longitude: Double, chosen: WeatherProvider?, keys: [WeatherProvider: String], http: any HTTPFetching
    ) async -> Report? {
        let keys = keys.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let providers = (chosen.map { [$0] } ?? allCases).filter { !$0.needsKey || keys[$0]?.isEmpty == false }
        let place = (latitude: rounded(latitude), longitude: rounded(longitude))
        let reports = await withTaskGroup(of: Report?.self) { group in
            for provider in providers {
                let key = keys[provider] ?? ""
                group.addTask {
                    let request = provider.request(latitude: place.latitude, longitude: place.longitude, key: key)
                    guard let data = try? await http.data(for: request), let weather = try? provider.weather(from: data)
                    else { return nil }
                    return Report(provider: provider, weather: weather)
                }
            }
            return await group.reduce(into: [Report]()) { all, report in
                if let report { all.append(report) }
            }
        }
        guard reports.count > 2 else { return providers.lazy.compactMap { p in reports.first { $0.provider == p } }.first }
        return reports.sorted { $0.weather.temperature < $1.weather.temperature }[reports.count / 2]
    }

    private static func rounded(_ degrees: Double) -> String {
        String((degrees * 10).rounded() / 10)
    }

    private func request(latitude: String, longitude: String, key: String) -> HTTPRequest {
        let address: String
        var items: [URLQueryItem]
        var headers: [String: String] = [:]
        switch self {
        case .openMeteo:
            address = "https://api.open-meteo.com/v1/forecast"
            items = [
                URLQueryItem(name: "latitude", value: latitude),
                URLQueryItem(name: "longitude", value: longitude),
                URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            ]
        case .metNorway:
            address = "https://api.met.no/weatherapi/locationforecast/2.0/compact"
            items = [URLQueryItem(name: "lat", value: latitude), URLQueryItem(name: "lon", value: longitude)]
            // Servis uygulamanın kendini tanıtmasını şart koşar.
            headers["User-Agent"] = "OLCStream"
        case .openWeather:
            address = "https://api.openweathermap.org/data/2.5/weather"
            items = [
                URLQueryItem(name: "lat", value: latitude), URLQueryItem(name: "lon", value: longitude),
                URLQueryItem(name: "units", value: "metric"), URLQueryItem(name: "appid", value: key),
            ]
        case .foreca:
            // Yer "boylam,enlem" sırasıyla yazılır.
            address = "https://weatherapi.foreca.net/api/v1/current/\(longitude),\(latitude)"
            items = [URLQueryItem(name: "tempunit", value: "C")]
            headers["Authorization"] = "Bearer \(key)"
        }
        var parts = URLComponents(string: address)!
        parts.queryItems = items
        return HTTPRequest(url: parts.url!, headers: headers)
    }

    func weather(from data: Data, now: Date = .now) throws -> Weather {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        switch self {
        case .openMeteo:
            let current = try decoder.decode(OpenMeteoAnswer.self, from: data).current
            return Weather(temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day == 1)
        case .metNorway:
            let hours = try decoder.decode(MetAnswer.self, from: data).properties.timeseries
            guard let hour = hours.last(where: { $0.time <= now }) ?? hours.first else {
                throw SourceError.unexpectedResponse
            }
            let symbol = hour.data.next_1_hours?.summary.symbol_code ?? ""
            return Weather(
                temperature: hour.data.instant.details.air_temperature, code: Self.code(metSymbol: symbol),
                isDay: !symbol.hasSuffix("_night"))
        case .openWeather:
            let answer = try decoder.decode(OpenWeatherAnswer.self, from: data)
            guard let sky = answer.weather.first else { throw SourceError.unexpectedResponse }
            return Weather(
                temperature: answer.main.temp, code: Self.code(openWeather: sky.id), isDay: !sky.icon.hasSuffix("n"))
        case .foreca:
            let current = try decoder.decode(ForecaAnswer.self, from: data).current
            return Weather(
                temperature: current.temperature, code: Self.code(foreca: current.symbol),
                isDay: !current.symbol.hasPrefix("n"))
        }
    }

    /// "lightrainshowers_day" gibi bir simge adını dünya hava koduna çevirir.
    private static func code(metSymbol symbol: String) -> Int {
        let name = symbol.prefix { $0 != "_" }
        if name.contains("thunder") { return 95 }
        if name.contains("snow") || name.contains("sleet") { return name.contains("showers") ? 85 : 71 }
        if name.contains("rain") { return name.contains("showers") ? 80 : 61 }
        switch name {
        case "clearsky": return 0
        case "fair", "partlycloudy": return 2
        case "fog": return 45
        case "cloudy": return 3
        default: return -1
        }
    }

    /// "d432": gündüz, bulutluluk (6 sis), yağış (2 sağanak, 4 gök gürültüsü), yağışın türü (0 yağmur, 1 sulu kar, 2 kar).
    private static func code(foreca symbol: String) -> Int {
        let digits = symbol.dropFirst().compactMap(\.wholeNumberValue)
        guard digits.count == 3 else { return -1 }
        let isSnow = digits[2] > 0
        switch digits[1] {
        case 4: return 95
        case 2: return isSnow ? 85 : 80
        case 1, 3: return isSnow ? 71 : 61
        default: break
        }
        switch digits[0] {
        case 0: return 0
        case 1, 2, 5: return 2
        case 3, 4: return 3
        case 6: return 45
        default: return -1
        }
    }

    private static func code(openWeather id: Int) -> Int {
        switch id {
        case 200..<300: 95
        case 300..<400: 51
        case 500..<520: 61
        case 520..<600: 80
        case 600..<700: 71
        case 700..<800: 45
        case 800: 0
        case 801, 802: 2
        case 803, 804: 3
        default: -1
        }
    }
}

private struct OpenMeteoAnswer: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int
    }
    let current: Current
}

private struct MetAnswer: Decodable {
    struct Properties: Decodable { let timeseries: [Hour] }
    struct Hour: Decodable {
        let time: Date
        let data: Values
    }
    struct Values: Decodable {
        struct Instant: Decodable { let details: Details }
        struct Details: Decodable { let air_temperature: Double }
        struct Next: Decodable { let summary: Summary }
        struct Summary: Decodable { let symbol_code: String }
        let instant: Instant
        let next_1_hours: Next?
    }
    let properties: Properties
}

private struct ForecaAnswer: Decodable {
    struct Current: Decodable {
        let symbol: String
        let temperature: Double
    }
    let current: Current
}

private struct OpenWeatherAnswer: Decodable {
    struct Main: Decodable { let temp: Double }
    struct Sky: Decodable {
        let id: Int
        let icon: String
    }
    let main: Main
    let weather: [Sky]
}
