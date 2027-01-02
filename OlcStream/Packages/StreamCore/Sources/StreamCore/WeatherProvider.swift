import Foundation

/// Hava durumunu veren servisler.
public enum WeatherProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case openMeteo
    case metNorway
    case openWeather
    case foreca
    case weatherAPI
    case pirateWeather
    case tomorrow
    case visualCrossing
    case weatherbit

    public struct Report: Equatable, Sendable {
        /// Birden fazlaysa hava bunların ortalamasıdır.
        public let providers: [WeatherProvider]
        public let weather: Weather
        /// Yakındaki gerçek ölçüme göre sıcaklığa eklenen derece.
        public var correction = 0.0
        /// Ölçümün yapıldığı en yakın istasyon.
        public var station: WeatherStation?
    }

    public var id: Self { self }

    public var name: String {
        switch self {
        case .openMeteo: "Open-Meteo"
        case .metNorway: tr("MET Norveç")
        case .openWeather: "OpenWeather"
        case .foreca: "Foreca"
        case .weatherAPI: "WeatherAPI"
        case .pirateWeather: "Pirate Weather"
        case .tomorrow: "Tomorrow.io"
        case .visualCrossing: "Visual Crossing"
        case .weatherbit: "Weatherbit"
        }
    }

    /// Kullanıcının kendi ücretsiz anahtarını ister.
    public var needsKey: Bool { self != .openMeteo && self != .metNorway }

    /// "Open-Meteo, MET Norveç ortalaması"
    public static func names(_ providers: [WeatherProvider]) -> String {
        providers.map(\.name).joined(separator: ", ") + (providers.count > 1 ? tr(" ortalaması") : "")
    }

    static func mean(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }

    /// Üç ve daha çok kaynakta ortancadan üç dereceden fazla sapan katılmaz.
    static func steadyMean(_ values: [Double]) -> Double? {
        guard values.count > 2 else { return mean(values) }
        let sorted = values.sorted()
        let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        return mean(values.filter { abs($0 - median) <= 3 }) ?? median
    }

    /// Sayıların ortalaması alınır. Gökyüzünün ortalaması olmaz: en çok kaynağın dediği, eşitlikte sıradaki ilk kaynağınki alınır.
    static func average(_ weathers: [Weather]) -> Weather? {
        guard let first = weathers.first, let temperature = steadyMean(weathers.map(\.temperature)) else { return nil }
        let known = weathers.filter { $0.code >= 0 }
        let votes = Dictionary(grouping: known, by: \.symbol).mapValues(\.count)
        let most = votes.values.max()
        let sky = known.first { votes[$0.symbol] == most } ?? first
        return Weather(temperature: temperature, code: sky.code, isDay: first.isDay, wind: mean(weathers.map(\.wind)))
    }

    /// `chosen` boşsa bütün kaynaklara sorar, ortalamalarını alır ve yakındaki istasyonun ölçümüyle düzeltir.
    /// Konum yaklaşık iki kilometreye yuvarlanır, tam yer gönderilmez. Daha kabası dağ ve sahilde dereceyi şaşırtır.
    public static func current(
        latitude: Double, longitude: Double, chosen: WeatherProvider?, keys: [WeatherProvider: String], http: any HTTPFetching,
        now: Date = .now
    ) async -> Report? {
        let keys = keys.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let providers = (chosen.map { [$0] } ?? allCases).filter { !$0.needsKey || keys[$0]?.isEmpty == false }
        let place = (latitude: rounded(latitude), longitude: rounded(longitude))
        async let measured = chosen == nil
            ? WeatherStation.quickCorrection(latitude: snapped(latitude), longitude: snapped(longitude), http: http) : nil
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
        guard let weather = average(ordered.map { $0.weather.lit(latitude: latitude, longitude: longitude, at: now) }) else { return nil }
        let sources = ordered.flatMap(\.providers)
        guard let found = await measured else { return Report(providers: sources, weather: weather) }
        return Report(
            providers: sources,
            weather: Weather(
                temperature: weather.temperature + found.degrees, code: weather.code, isDay: weather.isDay, wind: weather.wind),
            correction: found.degrees, station: found.station)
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

    /// WeatherAPI'nin üç günlük saat saat tahmini.
    static func weatherAPIHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        var parts = URLComponents(string: "https://api.weatherapi.com/v1/forecast.json")!
        parts.queryItems = [
            URLQueryItem(name: "key", value: key), URLQueryItem(name: "q", value: "\(rounded(latitude)),\(rounded(longitude))"),
            URLQueryItem(name: "days", value: "3"), URLQueryItem(name: "aqi", value: "no"), URLQueryItem(name: "alerts", value: "no"),
        ]
        return try weatherAPIHours(from: await http.data(for: HTTPRequest(url: parts.url!)))
    }

    static func weatherAPIHours(from data: Data) throws -> [Date: Weather] {
        let days = try JSONDecoder().decode(WeatherAPIForecast.self, from: data).forecast.forecastday
        return Dictionary(
            days.flatMap(\.hour).compactMap { hour in
                hour.time_epoch.map { (Date(timeIntervalSince1970: $0), hour.weather) }
            }, uniquingKeysWith: { first, _ in first })
    }

    /// Pirate Weather'ın iki günlük saat saat tahmini.
    static func pirateHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        let request = pirateRequest(
            latitude: rounded(latitude), longitude: rounded(longitude), key: key, leavingOut: "currently,minutely,alerts")
        return try pirateHours(from: await http.data(for: request))
    }

    static func pirateHours(from data: Data) throws -> [Date: Weather] {
        let answer = try JSONDecoder().decode(PirateAnswer.self, from: data)
        return Dictionary(
            (answer.hourly?.data ?? []).map { (Date(timeIntervalSince1970: $0.time), answer.weather(at: $0)) },
            uniquingKeysWith: { first, _ in first })
    }

    /// Anahtar adreste değil başlıkta gider. "ca": derece Celsius, rüzgâr saatte kilometre.
    private static func pirateRequest(latitude: String, longitude: String, key: String, leavingOut blocks: String) -> HTTPRequest {
        var parts = URLComponents(string: "https://api.pirateweather.net/forecast/key/\(latitude),\(longitude)")!
        parts.queryItems = [URLQueryItem(name: "units", value: "ca"), URLQueryItem(name: "exclude", value: blocks)]
        return HTTPRequest(url: parts.url!, headers: ["apikey": key])
    }

    /// Tomorrow.io'nun beş günlük saat saat tahmini.
    static func tomorrowHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        var parts = URLComponents(string: "https://api.tomorrow.io/v4/weather/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "location", value: "\(rounded(latitude)),\(rounded(longitude))"),
            URLQueryItem(name: "timesteps", value: "1h"), URLQueryItem(name: "units", value: "metric"),
        ]
        return try tomorrowHours(from: await http.data(for: HTTPRequest(url: parts.url!, headers: ["apikey": key])))
    }

    static func tomorrowHours(from data: Data) throws -> [Date: Weather] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let answer = try decoder.decode(TomorrowForecast.self, from: data)
        return Dictionary(
            answer.timelines.hourly.map { ($0.time, $0.weather(at: answer.location)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Visual Crossing'in on beş günlük saat saat tahmini. Geçmiş saatler ayrıca sayıldığından yalnızca tahmin istenir.
    static func visualCrossingHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        let request = visualCrossingRequest(
            place: "\(rounded(latitude)),\(rounded(longitude))", key: key, including: "hours,fcst")
        return try visualCrossingHours(from: await http.data(for: request))
    }

    static func visualCrossingHours(from data: Data) throws -> [Date: Weather] {
        let answer = try JSONDecoder().decode(VisualCrossingAnswer.self, from: data)
        return Dictionary(
            (answer.days ?? []).flatMap { $0.hours ?? [] }.compactMap { hour in
                answer.weather(at: hour).map { (Date(timeIntervalSince1970: hour.datetimeEpoch), $0) }
            }, uniquingKeysWith: { first, _ in first })
    }

    /// "metric": derece Celsius, rüzgâr saatte kilometre.
    private static func visualCrossingRequest(place: String, key: String, including sections: String) -> HTTPRequest {
        var parts = URLComponents(
            string: "https://weather.visualcrossing.com/VisualCrossingWebServices/rest/services/timeline/\(place)")!
        parts.queryItems = [
            URLQueryItem(name: "unitGroup", value: "metric"), URLQueryItem(name: "iconSet", value: "icons2"),
            URLQueryItem(name: "include", value: sections),
            URLQueryItem(name: "elements", value: "datetime,datetimeEpoch,temp,windspeed,cloudcover,icon"),
            URLQueryItem(name: "contentType", value: "json"), URLQueryItem(name: "key", value: key),
        ]
        return HTTPRequest(url: parts.url!)
    }

    /// Weatherbit'in iki günlük saat saat tahmini. Ücretsiz planda yoktur, o zaman yalnızca şimdiki havası kullanılır.
    static func weatherbitHours(latitude: Double, longitude: Double, key: String, http: any HTTPFetching) async throws -> [Date: Weather] {
        var parts = URLComponents(string: "https://api.weatherbit.io/v2.0/forecast/hourly")!
        parts.queryItems = [
            URLQueryItem(name: "lat", value: rounded(latitude)), URLQueryItem(name: "lon", value: rounded(longitude)),
            URLQueryItem(name: "hours", value: "48"), URLQueryItem(name: "key", value: key),
        ]
        return try weatherbitHours(from: await http.data(for: HTTPRequest(url: parts.url!)))
    }

    static func weatherbitHours(from data: Data) throws -> [Date: Weather] {
        let hours = try JSONDecoder().decode(WeatherbitAnswer.self, from: data).data
        return Dictionary(hours.map { (Date(timeIntervalSince1970: $0.ts), $0.weather) }, uniquingKeysWith: { first, _ in first })
    }

    private static func snapped(_ degrees: Double) -> Double { (degrees * 50).rounded() / 50 }

    static func rounded(_ degrees: Double) -> String { String(snapped(degrees)) }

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
            headers["User-Agent"] = "OlcStream"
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
        case .weatherAPI:
            address = "https://api.weatherapi.com/v1/current.json"
            items = [URLQueryItem(name: "key", value: key), URLQueryItem(name: "q", value: "\(latitude),\(longitude)")]
        case .tomorrow:
            address = "https://api.tomorrow.io/v4/weather/realtime"
            items = [URLQueryItem(name: "location", value: "\(latitude),\(longitude)"), URLQueryItem(name: "units", value: "metric")]
            headers["apikey"] = key
        case .weatherbit:
            address = "https://api.weatherbit.io/v2.0/current"
            items = [
                URLQueryItem(name: "lat", value: latitude), URLQueryItem(name: "lon", value: longitude),
                URLQueryItem(name: "key", value: key),
            ]
        case .visualCrossing:
            return Self.visualCrossingRequest(place: "\(latitude),\(longitude)/today", key: key, including: "current")
        case .pirateWeather:
            return Self.pirateRequest(latitude: latitude, longitude: longitude, key: key, leavingOut: "minutely,hourly,alerts")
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
        case .weatherAPI:
            return try decoder.decode(WeatherAPIAnswer.self, from: data).current.weather
        case .pirateWeather:
            let answer = try decoder.decode(PirateAnswer.self, from: data)
            guard let current = answer.currently else { throw SourceError.unexpectedResponse }
            return answer.weather(at: current)
        case .tomorrow:
            let answer = try decoder.decode(TomorrowAnswer.self, from: data)
            return answer.data.weather(at: answer.location)
        case .visualCrossing:
            let answer = try decoder.decode(VisualCrossingAnswer.self, from: data)
            guard let weather = answer.currentConditions.flatMap(answer.weather) else { throw SourceError.unexpectedResponse }
            return weather
        case .weatherbit:
            guard let current = try decoder.decode(WeatherbitAnswer.self, from: data).data.first else {
                throw SourceError.unexpectedResponse
            }
            return current.weather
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

    fileprivate static func code(weatherAPI id: Int) -> Int {
        switch id {
        case 1000: 0
        case 1003: 2
        case 1006, 1009: 3
        case 1030, 1135, 1147: 45
        case 1150, 1153: 51
        case 1072, 1168, 1171: 56
        case 1063, 1180, 1183, 1186, 1189: 61
        case 1192, 1195: 65
        case 1198, 1201: 66
        case 1069, 1204, 1207, 1237, 1249, 1252, 1261, 1264: 68
        case 1066, 1210, 1213, 1216, 1219: 71
        case 1114, 1117, 1222, 1225: 75
        case 1240, 1243, 1246: 80
        case 1255, 1258: 85
        case 1087, 1273, 1276, 1279, 1282: 95
        default: -1
        }
    }

    fileprivate static func code(tomorrow id: Int) -> Int {
        switch id {
        case 1000: 0
        case 1100: 1
        case 1101: 2
        case 1001, 1102: 3
        case 2000, 2100: 45
        case 4000: 51
        case 4001, 4200: 61
        case 4201: 65
        case 5000, 5001, 5100: 71
        case 5101: 75
        case 6000: 56
        case 6001, 6200, 6201: 66
        case 7000, 7101, 7102: 68
        case 8000: 95
        default: -1
        }
    }

    /// Kodları OpenWeather'ınkilere benzer, birkaçı ayrılır.
    fileprivate static func code(weatherbit id: Int) -> Int {
        switch id {
        case 610: 68
        case 751: 45
        case 900: 61
        default: code(openWeather: id)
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

private struct WeatherAPIAnswer: Decodable {
    struct Moment: Decodable {
        struct Condition: Decodable { let code: Int }
        /// Yalnızca saatlik tahminde gelir.
        let time_epoch: Double?
        let temp_c: Double
        let is_day: Int
        let wind_kph: Double?
        let condition: Condition

        var weather: Weather {
            Weather(temperature: temp_c, code: WeatherProvider.code(weatherAPI: condition.code), isDay: is_day == 1, wind: wind_kph)
        }
    }
    let current: Moment
}

private struct WeatherAPIForecast: Decodable {
    struct Days: Decodable { let forecastday: [Day] }
    struct Day: Decodable { let hour: [WeatherAPIAnswer.Moment] }
    let forecast: Days
}

private struct PirateAnswer: Decodable {
    struct Hours: Decodable { let data: [Moment] }
    struct Days: Decodable { let data: [Day] }
    struct Moment: Decodable {
        let time, temperature: Double
        let icon: String
        let windSpeed: Double?
        /// 0 ile 1 arası.
        let cloudCover: Double?
    }
    struct Day: Decodable { let sunriseTime, sunsetTime: Double? }
    let currently: Moment?
    let hourly: Hours?
    let daily: Days?

    func weather(at moment: Moment) -> Weather {
        let code = switch moment.icon {
        case "clear-day", "clear-night": 0
        case "partly-cloudy-day", "partly-cloudy-night": 2
        case "cloudy": 3
        case "fog": 45
        case "rain": 61
        case "sleet": 68
        case "snow": 71
        case "thunderstorm": 95
        // Rüzgârlı havada gökyüzünü ayrıca söylemez.
        case "wind": (moment.cloudCover ?? 0) > 0.7 ? 3 : (moment.cloudCover ?? 0) > 0.3 ? 2 : 0
        default: -1
        }
        return Weather(temperature: moment.temperature, code: code, isDay: isDay(moment), wind: moment.windSpeed)
    }

    private func isDay(_ moment: Moment) -> Bool {
        if moment.icon.hasSuffix("-day") { return true }
        if moment.icon.hasSuffix("-night") { return false }
        return (daily?.data ?? []).contains { day in
            guard let sunrise = day.sunriseTime, let sunset = day.sunsetTime else { return false }
            return sunrise <= moment.time && moment.time < sunset
        }
    }
}

private struct TomorrowAnswer: Decodable {
    struct Place: Decodable { let lat, lon: Double }
    struct Moment: Decodable {
        struct Values: Decodable {
            let temperature: Double
            let weatherCode: Int?
            /// Saniyede metre.
            let windSpeed: Double?
        }
        let time: Date
        let values: Values

        /// Gündüz olup olmadığını söylemez, güneşin yerinden bulunur.
        func weather(at place: Place) -> Weather {
            Weather(
                temperature: values.temperature, code: WeatherProvider.code(tomorrow: values.weatherCode ?? 0),
                isDay: SunPhase.isDay(latitude: place.lat, longitude: place.lon, at: time), wind: values.windSpeed.map { $0 * 3.6 })
        }
    }
    let data: Moment
    let location: Place
}

private struct TomorrowForecast: Decodable {
    struct Timelines: Decodable { let hourly: [TomorrowAnswer.Moment] }
    let timelines: Timelines
    let location: TomorrowAnswer.Place
}

private struct VisualCrossingAnswer: Decodable {
    struct Day: Decodable { let hours: [Moment]? }
    struct Moment: Decodable {
        let datetimeEpoch: Double
        let temp: Double?
        let windspeed: Double?
        /// Yüzde.
        let cloudcover: Double?
        let icon: String?
    }
    let latitude, longitude: Double
    let days: [Day]?
    let currentConditions: Moment?

    func weather(at moment: Moment) -> Weather? {
        guard let temperature = moment.temp else { return nil }
        let icon = moment.icon ?? ""
        let clouds = moment.cloudcover ?? 0
        let code = switch icon {
        case "clear-day", "clear-night": 0
        case "partly-cloudy-day", "partly-cloudy-night": 2
        case "cloudy": 3
        case "fog": 45
        case "rain": 61
        case "showers-day", "showers-night": 80
        case "sleet", "rain-snow", "hail": 68
        case "snow": 71
        case "snow-showers-day", "snow-showers-night": 85
        case _ where icon.hasPrefix("thunder"): 95
        // Rüzgârlı havada gökyüzünü ayrıca söylemez.
        case "wind": clouds > 90 ? 3 : clouds > 20 ? 2 : 0
        default: -1
        }
        let isDay = icon.hasSuffix("-day") || !icon.hasSuffix("-night") && SunPhase.isDay(
            latitude: latitude, longitude: longitude, at: Date(timeIntervalSince1970: moment.datetimeEpoch))
        return Weather(temperature: temperature, code: code, isDay: isDay, wind: moment.windspeed)
    }
}

private struct WeatherbitAnswer: Decodable {
    struct Moment: Decodable {
        struct Sky: Decodable { let code: Int }
        let ts: Double
        let temp: Double
        /// Saniyede metre.
        let wind_spd: Double?
        /// Gündüz "d", gece "n".
        let pod: String?
        let sky: Sky?

        enum CodingKeys: String, CodingKey {
            case ts, temp, wind_spd, pod
            case sky = "weather"
        }

        var weather: Weather {
            Weather(
                temperature: temp, code: sky.map { WeatherProvider.code(weatherbit: $0.code) } ?? -1, isDay: pod != "n",
                wind: wind_spd.map { $0 * 3.6 })
        }
    }
    let data: [Moment]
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
