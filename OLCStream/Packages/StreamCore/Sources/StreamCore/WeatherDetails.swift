import Foundation

/// Rüzgâr, nem, saatlik ve on günlük tahmin, Open-Meteo'dan.
public struct WeatherDetails: Equatable, Sendable {
    public struct Hour: Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        public let weather: Weather
        /// Yağış olasılığı, yüzde.
        public let chance: Int?
        public let gust: Double?
        public let feelsLike: Double?
        public let uv: Double?
        /// O saat düşecek yağış, milimetre.
        public let rain: Double?
        /// Avrupa hava kalitesi ölçüsü.
        public var airQuality: Int?
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        public let code: Int
        public let high: Double
        public let low: Double
        public let feelsHigh: Double?
        public let feelsLow: Double?
        public let chance: Int?
        /// Toplam yağış, milimetre.
        public let rain: Double?
        public let gust: Double?
        public let uv: Double?
        public let sunrise: Date?
        public let sunset: Date?

        /// Günün simgesi, rüzgâra bakmadan.
        public var weather: Weather { Weather(temperature: high, code: code, isDay: true) }
    }

    public struct Warning: Equatable, Sendable, Identifiable {
        public enum Kind: String, CaseIterable, Sendable {
            case storm, wind, hail, thunder, downpour, snow, ice, frost, heat, fog
        }

        public var id: Kind { kind }
        public let kind: Kind
        public let start: Date
        /// Hamle, derece gibi ölçü.
        public let value: Int?
    }

    public let feelsLike: Double?
    public let humidity: Int?
    /// Saatte kilometre.
    public let wind: Double?
    public let gust: Double?
    /// Rüzgârın estiği yön, derece.
    public let direction: Double?
    public let pressure: Int?
    /// Kilometre.
    public let visibility: Double?
    public let uv: Double?
    /// Bulutluluk, yüzde.
    public let clouds: Int?
    public let dewPoint: Double?
    /// Avrupa hava kalitesi ölçüsü. Ayrı sorulur, gelmeyebilir.
    public var airQuality: Int?
    public private(set) var hours: [Hour]
    public let days: [Day]
    public let timeZone: TimeZone

    /// Konum onda bir dereceye (yaklaşık on kilometre) yuvarlanır.
    public static func load(latitude: Double, longitude: Double, http: any HTTPFetching, now: Date = .now) async throws -> WeatherDetails {
        func rounded(_ degrees: Double) -> String { String((degrees * 10).rounded() / 10) }
        let place = [URLQueryItem(name: "latitude", value: rounded(latitude)), URLQueryItem(name: "longitude", value: rounded(longitude))]
        func request(_ address: String, _ items: [URLQueryItem]) -> HTTPRequest {
            var parts = URLComponents(string: address)!
            parts.queryItems = place + items
            return HTTPRequest(url: parts.url!)
        }
        let forecast = request(
            "https://api.open-meteo.com/v1/forecast",
            [
                URLQueryItem(name: "current", value: "apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,surface_pressure,visibility,uv_index,cloud_cover,dew_point_2m"),
                URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,precipitation,weather_code,is_day,wind_speed_10m,wind_gusts_10m,apparent_temperature,uv_index"),
                URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,wind_gusts_10m_max,uv_index_max,apparent_temperature_max,apparent_temperature_min,sunrise,sunset"),
                URLQueryItem(name: "forecast_hours", value: "25"), URLQueryItem(name: "forecast_days", value: "10"),
                URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "timeformat", value: "unixtime"),
            ])
        let air = request("https://air-quality-api.open-meteo.com/v1/air-quality", [
            URLQueryItem(name: "current", value: "european_aqi"), URLQueryItem(name: "hourly", value: "european_aqi"),
            URLQueryItem(name: "forecast_hours", value: "25"), URLQueryItem(name: "timeformat", value: "unixtime"),
        ])
        async let quality = try? http.data(for: air)
        var details = try WeatherDetails(data: await http.data(for: forecast))
        if let data = await quality, let air = try? JSONDecoder().decode(Air.self, from: data) {
            details.airQuality = air.current.european_aqi.map { Int($0) }
            let known = Dictionary(zip(air.hourly.time, air.hourly.european_aqi), uniquingKeysWith: { first, _ in first })
            for index in details.hours.indices {
                details.hours[index].airQuality = known[details.hours[index].start.timeIntervalSince1970].flatMap { $0 }.map { Int($0) }
            }
        }
        return details
    }

    init(data: Data) throws {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let current = answer.current
        feelsLike = current.apparent_temperature
        humidity = current.relative_humidity_2m.map { Int($0.rounded()) }
        wind = current.wind_speed_10m
        gust = current.wind_gusts_10m
        direction = current.wind_direction_10m
        pressure = current.surface_pressure.map { Int($0.rounded()) }
        visibility = current.visibility.map { $0 / 1000 }
        uv = current.uv_index
        clouds = current.cloud_cover.map { Int($0.rounded()) }
        dewPoint = current.dew_point_2m
        timeZone = answer.timezone.flatMap(TimeZone.init(identifier:)) ?? .current

        func value<T>(_ list: [T?], _ index: Int) -> T? { list.indices.contains(index) ? list[index] : nil }
        let hourly = answer.hourly
        hours = hourly.time.indices.compactMap { index -> Hour? in
            guard let temperature = value(hourly.temperature_2m, index), let code = value(hourly.weather_code, index) else { return nil }
            let rain = hourly.precipitation.flatMap { value($0, index + 1) }
            return Hour(
                start: Date(timeIntervalSince1970: hourly.time[index]),
                weather: Weather(
                    temperature: temperature, code: code, isDay: value(hourly.is_day, index) != 0,
                    wind: value(hourly.wind_speed_10m, index)),
                // Saatin olasılığı bir önceki saat içindir.
                chance: value(hourly.precipitation_probability, index + 1).map { Int($0) },
                gust: value(hourly.wind_gusts_10m, index), feelsLike: value(hourly.apparent_temperature, index),
                uv: value(hourly.uv_index, index), rain: rain)
        }
        let daily = answer.daily
        days = daily.time.indices.compactMap { index in
            guard let high = value(daily.temperature_2m_max, index), let low = value(daily.temperature_2m_min, index) else { return nil }
            return Day(
                start: Date(timeIntervalSince1970: daily.time[index]), code: value(daily.weather_code, index) ?? -1, high: high, low: low,
                feelsHigh: value(daily.apparent_temperature_max, index), feelsLow: value(daily.apparent_temperature_min, index),
                chance: value(daily.precipitation_probability_max, index).map { Int($0) },
                rain: value(daily.precipitation_sum, index),
                gust: value(daily.wind_gusts_10m_max, index), uv: value(daily.uv_index_max, index),
                sunrise: value(daily.sunrise, index).map { Date(timeIntervalSince1970: $0) },
                sunset: value(daily.sunset, index).map { Date(timeIntervalSince1970: $0) })
        }
    }

    /// Önümüzdeki bir günde dikkat isteyenler, tehlikelisi başta.
    public var warnings: [Warning] {
        func first(_ kind: Warning.Kind, value: ((Hour) -> Double?)? = nil, highest: Bool = true, where matches: (Hour) -> Bool) -> Warning? {
            let found = hours.filter(matches)
            guard let start = found.first?.start else { return nil }
            let values = value.map { found.compactMap($0) } ?? []
            return Warning(kind: kind, start: start, value: (highest ? values.max() : values.min()).map { Int($0.rounded()) })
        }
        // Fırtına: ortalama 8 Beaufort ya da saatte 80 kilometreyi aşan hamle.
        let storm = first(.storm, value: \.gust) { ($0.weather.wind ?? 0) >= 62 || ($0.gust ?? 0) >= 80 }
        return [
            storm,
            first(.hail) { [96, 99].contains($0.weather.code) },
            first(.thunder) { $0.weather.code == 95 },
            // Saatte 7,5 milimetreyi aşan yağmur şiddetli sayılır.
            first(.downpour, value: \.rain) { hour in
                let isSnow = (71...77).contains(hour.weather.code) || [85, 86].contains(hour.weather.code)
                return [65, 82].contains(hour.weather.code) || (!isSnow && (hour.rain ?? 0) >= 7.5)
            },
            first(.snow) { [75, 86].contains($0.weather.code) },
            first(.ice) { [56, 57, 66, 67].contains($0.weather.code) },
            storm == nil ? first(.wind, value: \.gust) { ($0.weather.wind ?? 0) >= 39 || ($0.gust ?? 0) >= 60 } : nil,
            first(.heat, value: \.weather.temperature) { $0.weather.temperature >= 38 },
            first(.frost, value: \.weather.temperature, highest: false) { $0.weather.temperature <= 0 },
            first(.fog) { [45, 48].contains($0.weather.code) },
        ].compactMap { $0 }
    }

    public var windDirection: String? {
        direction.map {
            ["Kuzey", "Kuzeydoğu", "Doğu", "Güneydoğu", "Güney", "Güneybatı", "Batı", "Kuzeybatı"][Int(($0 / 45).rounded()) % 8]
        }
    }

    public static func uvLevel(_ uv: Double) -> String {
        switch uv.rounded() {
        case ..<3: "Düşük"
        case ..<6: "Orta"
        case ..<8: "Yüksek"
        case ..<11: "Çok yüksek"
        default: "Aşırı"
        }
    }

    public var airQualityLevel: String? {
        airQuality.map(Self.airQualityLevel)
    }

    public static func airQualityLevel(_ value: Int) -> String {
        switch value {
        case ...20: "Çok iyi"
        case ...40: "İyi"
        case ...60: "Orta"
        case ...80: "Kötü"
        case ...100: "Çok kötü"
        default: "Tehlikeli"
        }
    }

    private struct Air: Decodable {
        struct Current: Decodable { let european_aqi: Double? }
        struct Hours: Decodable {
            let time: [Double]
            let european_aqi: [Double?]
        }
        let current: Current
        let hourly: Hours
    }

    private struct Answer: Decodable {
        struct Current: Decodable {
            let apparent_temperature, relative_humidity_2m, wind_speed_10m, wind_gusts_10m, wind_direction_10m: Double?
            let surface_pressure, visibility, uv_index, cloud_cover, dew_point_2m: Double?
        }
        struct Hours: Decodable {
            let time: [Double]
            let temperature_2m, precipitation_probability, wind_speed_10m, wind_gusts_10m, apparent_temperature, uv_index: [Double?]
            let precipitation: [Double?]?
            let weather_code, is_day: [Int?]
        }
        struct Days: Decodable {
            let time: [Double]
            let weather_code: [Int?]
            let temperature_2m_max, temperature_2m_min, precipitation_probability_max, precipitation_sum, wind_gusts_10m_max, uv_index_max: [Double?]
            let apparent_temperature_max, apparent_temperature_min: [Double?]
            let sunrise, sunset: [Double?]
        }
        let timezone: String?
        let current: Current
        let hourly: Hours
        let daily: Days
    }
}

extension WeatherDetails.Warning.Kind {
    public var title: String {
        switch self {
        case .storm: "Fırtına"
        case .wind: "Kuvvetli rüzgâr"
        case .hail: "Dolu"
        case .thunder: "Gök gürültülü fırtına"
        case .downpour: "Şiddetli yağmur"
        case .snow: "Yoğun kar"
        case .ice: "Buzlu yağmur"
        case .frost: "Don"
        case .heat: "Aşırı sıcak"
        case .fog: "Sis"
        }
    }

    /// SF Symbols adı.
    public var symbol: String {
        switch self {
        case .storm: "tornado"
        case .wind: "wind"
        case .hail: "cloud.hail.fill"
        case .thunder: "cloud.bolt.rain.fill"
        case .downpour: "cloud.heavyrain.fill"
        case .snow: "cloud.snow.fill"
        case .ice: "cloud.sleet.fill"
        case .frost: "thermometer.snowflake"
        case .heat: "thermometer.sun.fill"
        case .fog: "cloud.fog.fill"
        }
    }

    public var advice: String {
        switch self {
        case .storm: "Mümkünse dışarı çıkma, balkondaki eşyaları içeri al."
        case .wind: "Ağaç altında ve tabela yakınında durma."
        case .hail: "Aracını kapalı yere al, dışarıda kalma."
        case .thunder: "Açık alanda ve ağaç altında durma."
        case .downpour: "Su baskını olabilir, alt geçitlerden ve dere kenarından uzak dur."
        case .snow: "Yollar kapanabilir, zincirsiz yola çıkma."
        case .ice: "Yollar çok kaygan olabilir."
        case .frost: "Yollarda buzlanma olabilir."
        case .heat: "Öğle saatlerinde güneşte kalma, bol su iç."
        case .fog: "Araç kullanıyorsan yavaş git."
        }
    }
}

extension WeatherDetails.Warning {
    /// "Hamle saatte 85 km" veya "En düşük -3°".
    public var measure: String? {
        guard let value else { return nil }
        return switch kind {
        case .storm, .wind: "Hamle saatte \(value) km"
        case .downpour: "Saatte \(value) mm"
        case .heat: "En yüksek \(value)°"
        case .frost: "En düşük \(value)°"
        default: nil
        }
    }
}

/// Ayın evresi, ortalama ay süresinden hesaplanır.
public enum MoonPhase: Int, CaseIterable, Sendable {
    case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent

    public init(at date: Date) {
        let month = 29.530588853
        // 6 Ocak 2000, 18.14 UTC yeni aydı.
        let age = (date.timeIntervalSince1970 - 947_182_440) / 86_400
        let part = (age / month) - (age / month).rounded(.down)
        self = Self(rawValue: Int((part * 8).rounded()) % 8) ?? .new
    }

    public var title: String {
        ["Yeni ay", "Hilal", "İlk dördün", "Şişkin ay", "Dolunay", "Şişkin ay", "Son dördün", "Hilal"][rawValue]
    }

    public var symbol: String {
        [
            "moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
            "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent",
        ][rawValue]
    }
}
