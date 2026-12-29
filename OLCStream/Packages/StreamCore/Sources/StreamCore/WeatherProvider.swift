import Foundation

/// Hava durumunu veren servisler.
public enum WeatherProvider: String, CaseIterable, Identifiable, Sendable {
    case openMeteo
    case metNorway
    case openWeather
    case foreca

    public struct Report: Equatable, Sendable {
        /// Birden fazlaysa hava bunların ortalamasıdır.
        public let providers: [WeatherProvider]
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

    /// "Open-Meteo, MET Norveç ortalaması"
    public static func names(_ providers: [WeatherProvider]) -> String {
        providers.map(\.name).joined(separator: ", ") + (providers.count > 1 ? " ortalaması" : "")
    }

    static func mean(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }

    /// Sayıların ortalaması alınır. Gökyüzünün ortalaması olmaz: en çok kaynağın dediği, eşitlikte sıradaki ilk kaynağınki alınır.
    static func average(_ weathers: [Weather]) -> Weather? {
        guard let first = weathers.first, let temperature = mean(weathers.map(\.temperature)) else { return nil }
        let known = weathers.filter { $0.code >= 0 }
        let votes = Dictionary(grouping: known, by: \.symbol).mapValues(\.count)
        let most = votes.values.max()
        let sky = known.first { votes[$0.symbol] == most } ?? first
        return Weather(temperature: temperature, code: sky.code, isDay: first.isDay, wind: mean(weathers.map(\.wind)))
    }

    /// `chosen` boşsa bütün kaynaklara sorar ve ortalamalarını alır.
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
                    return Report(providers: [provider], weather: weather)
                }
            }
            return await group.reduce(into: [Report]()) { all, report in
                if let report { all.append(report) }
            }
        }
        let ordered = providers.compactMap { provider in reports.first { $0.providers == [provider] } }
        guard let weather = average(ordered.map(\.weather)) else { return nil }
        return Report(providers: ordered.flatMap(\.providers), weather: weather)
    }

    /// MET Norveç'in saat saat sıcaklığı ve rüzgârı, ilk iki üç gün için.
    static func metHours(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> [Date: Weather] {
        let request = metNorway.request(latitude: rounded(latitude), longitude: rounded(longitude), key: "")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let answer = try decoder.decode(MetAnswer.self, from: await http.data(for: request))
        // Sonraki günler altı saatte bir verilir, en yüksek ve en düşüğü tutmaz.
        let hours = answer.properties.timeseries.filter { $0.data.next_1_hours != nil }
        return Dictionary(hours.map { hour in
            let details = hour.data.instant.details
            let symbol = hour.data.next_1_hours?.summary.symbol_code ?? ""
            let weather = Weather(
                temperature: details.air_temperature, code: code(metSymbol: symbol), isDay: !symbol.hasSuffix("_night"),
                wind: details.wind_speed.map { $0 * 3.6 })
            return (hour.time, weather)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// MET Norveç'in yağış beklediği saatlerin bitişi, değeri kar olup olmadığıdır.
    static func metWetHours(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> [Date: Bool] {
        let request = metNorway.request(latitude: rounded(latitude), longitude: rounded(longitude), key: "")
        return try metWetHours(from: await http.data(for: request))
    }

    static func metWetHours(from data: Data) throws -> [Date: Bool] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var wet: [Date: Bool] = [:]
        for step in try decoder.decode(MetAnswer.self, from: data).properties.timeseries {
            // İlk günler saat saat, sonrakiler altı saatlik toplamla gelir.
            let isHourly = step.data.next_1_hours != nil
            guard let next = step.data.next_1_hours ?? step.data.next_6_hours,
                  (next.details?.precipitation_amount ?? 0) >= (isHourly ? 0.1 : 0.5) else { continue }
            let isSnow = next.summary.symbol_code.contains("snow")
            for hour in 1...(isHourly ? 1 : 6) { wet[step.time.addingTimeInterval(Double(hour) * 3600)] = isSnow }
        }
        return wet
    }

    /// OpenWeather'ın beş günlük tahmini. Üç saatte bir gelir, aradaki saatler iki yanındakinden hesaplanır.
    static func openWeatherHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        var parts = URLComponents(string: "https://api.openweathermap.org/data/2.5/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "lat", value: rounded(latitude)), URLQueryItem(name: "lon", value: rounded(longitude)),
            URLQueryItem(name: "units", value: "metric"), URLQueryItem(name: "appid", value: key),
        ]
        return try openWeatherHours(from: await http.data(for: HTTPRequest(url: parts.url!)))
    }

    static func openWeatherHours(from data: Data) throws -> [Date: Weather] {
        let steps = try JSONDecoder().decode(OpenWeatherForecast.self, from: data).list
        var hours: [Date: Weather] = [:]
        func add(_ step: OpenWeatherForecast.Step, at time: Double, temperature: Double, wind: Double?) {
            hours[Date(timeIntervalSince1970: time)] = Weather(
                temperature: temperature, code: step.weather.first.map { code(openWeather: $0.id) } ?? -1,
                isDay: step.weather.first?.icon.hasSuffix("n") != true, wind: wind.map { $0 * 3.6 })
        }
        for (step, next) in zip(steps, steps.dropFirst()) where next.dt > step.dt {
            for time in stride(from: step.dt, to: next.dt, by: 3600) {
                let share = (time - step.dt) / (next.dt - step.dt)
                let temperature = step.main.temp + (next.main.temp - step.main.temp) * share
                let speeds = (step.wind?.speed, next.wind?.speed)
                let wind = if let from = speeds.0, let to = speeds.1 { from + (to - from) * share } else { speeds.0 }
                add(share < 0.5 ? step : next, at: time, temperature: temperature, wind: wind)
            }
        }
        if let last = steps.last { add(last, at: last.dt, temperature: last.main.temp, wind: last.wind?.speed) }
        return hours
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
                URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,wind_speed_10m"),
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
            return Weather(
                temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day == 1,
                wind: current.wind_speed_10m)
        case .metNorway:
            let hours = try decoder.decode(MetAnswer.self, from: data).properties.timeseries
            guard let hour = hours.last(where: { $0.time <= now }) ?? hours.first else {
                throw SourceError.unexpectedResponse
            }
            let symbol = hour.data.next_1_hours?.summary.symbol_code ?? ""
            return Weather(
                temperature: hour.data.instant.details.air_temperature, code: Self.code(metSymbol: symbol),
                isDay: !symbol.hasSuffix("_night"),
                wind: hour.data.instant.details.wind_speed.map { $0 * 3.6 })
        case .openWeather:
            let answer = try decoder.decode(OpenWeatherAnswer.self, from: data)
            guard let sky = answer.weather.first else { throw SourceError.unexpectedResponse }
            return Weather(
                temperature: answer.main.temp, code: Self.code(openWeather: sky.id), isDay: !sky.icon.hasSuffix("n"),
                wind: answer.wind?.speed.map { $0 * 3.6 })
        case .foreca:
            let current = try decoder.decode(ForecaAnswer.self, from: data).current
            return Weather(
                temperature: current.temperature, code: Self.code(foreca: current.symbol),
                isDay: !current.symbol.hasPrefix("n"),
                wind: current.windSpeed.map { $0 * 3.6 })
        }
    }

    /// "lightrainshowers_day" gibi bir simge adını dünya hava koduna çevirir.
    private static func code(metSymbol symbol: String) -> Int {
        let name = symbol.prefix { $0 != "_" }
        if name.contains("thunder") { return 95 }
        let isHeavy = name.hasPrefix("heavy")
        if name.contains("sleet") { return 68 }
        if name.contains("snow") { return name.contains("showers") ? 85 : isHeavy ? 75 : 71 }
        if name.contains("rain") { return name.contains("showers") ? 80 : isHeavy ? 65 : 61 }
        switch name {
        case "clearsky": return 0
        case "fair": return 1
        case "partlycloudy": return 2
        case "fog": return 45
        case "cloudy": return 3
        default: return -1
        }
    }

    /// "d432": gündüz, bulutluluk (6 sis), yağış (2 sağanak, 4 gök gürültüsü), yağışın türü (0 yağmur, 1 sulu kar, 2 kar).
    static func code(foreca symbol: String) -> Int {
        let digits = symbol.dropFirst().compactMap(\.wholeNumberValue)
        guard digits.count == 3 else { return -1 }
        if digits[1] > 0, digits[1] < 4, digits[2] == 1 { return 68 }
        let isSnow = digits[2] == 2
        switch digits[1] {
        case 4: return 95
        case 2: return isSnow ? 85 : 80
        case 1, 3: return isSnow ? 71 : 61
        default: break
        }
        switch digits[0] {
        case 0: return 0
        case 1: return 1
        case 2, 5: return 2
        case 3, 4: return 3
        case 6: return 45
        default: return -1
        }
    }

    private static func code(openWeather id: Int) -> Int {
        switch id {
        case 200..<300: 95
        case 300..<400: 51
        case 502...504: 65
        case 511: 66
        case 500..<520: 61
        case 520..<600: 80
        case 602: 75
        case 611...616: 68
        case 620...622: 85
        case 600..<700: 71
        case 731, 751, 761, 762: 7
        case 771: 18
        case 781: 19
        case 700..<800: 45
        case 800: 0
        case 801: 1
        case 802: 2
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
        let wind_speed_10m: Double?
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
        struct Details: Decodable {
            let air_temperature: Double
            let wind_speed: Double?
        }
        struct Next: Decodable {
            let summary: Summary
            let details: Amount?
        }
        struct Amount: Decodable { let precipitation_amount: Double? }
        struct Summary: Decodable { let symbol_code: String }
        let instant: Instant
        let next_1_hours: Next?
        let next_6_hours: Next?
    }
    let properties: Properties
}

private struct ForecaAnswer: Decodable {
    struct Current: Decodable {
        let symbol: String
        let temperature: Double
        let windSpeed: Double?
    }
    let current: Current
}

private struct OpenWeatherForecast: Decodable {
    struct Step: Decodable {
        let dt: Double
        let main: OpenWeatherAnswer.Main
        let wind: OpenWeatherAnswer.Wind?
        let weather: [OpenWeatherAnswer.Sky]
    }
    let list: [Step]
}

private struct OpenWeatherAnswer: Decodable {
    struct Main: Decodable { let temp: Double }
    struct Sky: Decodable {
        let id: Int
        let icon: String
    }
    struct Wind: Decodable { let speed: Double? }
    let main: Main
    let wind: Wind?
    let weather: [Sky]
}
