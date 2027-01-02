import Foundation

/// Rüzgâr, nem, saatlik ve on günlük tahmin. "Dinamik"te kaynakların ortalaması.
public struct WeatherDetails: Codable, Equatable, Sendable {
    public struct Hour: Codable, Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        public internal(set) var weather: Weather
        /// Yağış olasılığı, yüzde.
        public internal(set) var chance: Int?
        public internal(set) var gust: Double?
        public internal(set) var feelsLike: Double?
        public internal(set) var uv: Double?
        /// O saat düşecek yağış, milimetre.
        public internal(set) var rain: Double?
        /// Avrupa hava kalitesi ölçüsü.
        public var airQuality: Int?
    }

    public struct Day: Codable, Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        public internal(set) var code: Int
        public internal(set) var high: Double
        public internal(set) var low: Double
        public internal(set) var feelsHigh: Double?
        public internal(set) var feelsLow: Double?
        public internal(set) var chance: Int?
        /// Toplam yağış, milimetre.
        public internal(set) var rain: Double?
        public internal(set) var gust: Double?
        public internal(set) var uv: Double?
        public internal(set) var sunrise: Date?
        public internal(set) var sunset: Date?

        /// Günün simgesi, rüzgâra bakmadan.
        public var weather: Weather { Weather(temperature: high, code: code, isDay: true) }
    }

    public struct Warning: Codable, Equatable, Sendable, Identifiable {
        public enum Kind: String, CaseIterable, Codable, Sendable {
            case storm, wind, hail, thunder, downpour, snow, ice, frost, heat, fog
        }

        public var id: Kind { kind }
        public let kind: Kind
        public let start: Date
        /// Hamle, derece gibi ölçü.
        public let value: Int?
    }

    public internal(set) var feelsLike: Double?
    public internal(set) var humidity: Int?
    /// Saatte kilometre.
    public internal(set) var wind: Double?
    public internal(set) var gust: Double?
    /// Rüzgârın estiği yön, derece.
    public internal(set) var direction: Double?
    public internal(set) var pressure: Int?
    /// Kilometre.
    public internal(set) var visibility: Double?
    public internal(set) var uv: Double?
    /// Bulutluluk, yüzde.
    public internal(set) var clouds: Int?
    public internal(set) var dewPoint: Double?
    /// Avrupa hava kalitesi ölçüsü. Ayrı sorulur, gelmeyebilir.
    public var airQuality: Int?
    public internal(set) var hours: [Hour]
    public internal(set) var days: [Day]
    public let timeZone: TimeZone
    /// Tahminin geldiği yerler. Hava kalitesi her zaman Open-Meteo'dandır.
    public internal(set) var providers = [WeatherProvider.openMeteo]
    /// Önümüzdeki bir saatte eşit aralıklarla yağış, saatte milimetre. Foreca dakika dakika, Open-Meteo çeyrek saatte bir verir.
    public internal(set) var rainRates: [Double] = []

    /// Bir saat içinde yağış bekleniyor mu.
    public var isRainNear: Bool { rainRates.contains { $0 >= 0.1 } }

    /// `chosen` boşsa Open-Meteo, MET Norveç ve anahtarı varsa Foreca ile OpenWeather'ın ortalaması. MET Norveç ve OpenWeather on günlük
    /// tahmini saat saat vermez, seçilirlerse Open-Meteo'nunki gösterilir. Foreca yanıt vermezse de öyle.
    public static func load(
        latitude: Double, longitude: Double, chosen: WeatherProvider? = nil, keys: [WeatherProvider: String] = [:],
        http: any HTTPFetching,
        now: Date = .now
    ) async throws -> WeatherDetails {
        let keys = keys.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Anahtarı boş olan kaynağa sorulmaz.
        func extraKey(_ provider: WeatherProvider) -> String? { keys[provider].flatMap { chosen == nil && !$0.isEmpty ? $0 : nil } }
        let key = keys[.foreca] ?? ""
        let asksForeca = !key.isEmpty && (chosen == nil || chosen == .foreca)
        let place = [longitude, latitude].map(WeatherProvider.rounded).joined(separator: ",")
        async let forecaAnswer = asksForeca ? try? ForecaForecast.load(place: place, key: key, http: http) : nil
        async let metAnswer = chosen == nil ? try? WeatherProvider.metHours(latitude: latitude, longitude: longitude, http: http) : nil
        let secondKey = extraKey(.openWeather)
        async let openWeatherAnswer = secondKey != nil
            ? try? WeatherProvider.openWeatherHours(latitude: latitude, longitude: longitude, key: secondKey ?? "", http: http) : nil
        let thirdKey = extraKey(.weatherAPI)
        async let weatherAPIAnswer = thirdKey != nil
            ? try? WeatherProvider.weatherAPIHours(latitude: latitude, longitude: longitude, key: thirdKey ?? "", http: http) : nil
        let fourthKey = extraKey(.pirateWeather)
        async let pirateAnswer = fourthKey != nil
            ? try? WeatherProvider.pirateHours(latitude: latitude, longitude: longitude, key: fourthKey ?? "", http: http) : nil
        let fifthKey = extraKey(.tomorrow)
        async let tomorrowAnswer = fifthKey != nil
            ? try? WeatherProvider.tomorrowHours(latitude: latitude, longitude: longitude, key: fifthKey ?? "", http: http) : nil
        let sixthKey = extraKey(.visualCrossing)
        async let visualCrossingAnswer = sixthKey != nil
            ? try? WeatherProvider.visualCrossingHours(latitude: latitude, longitude: longitude, key: sixthKey ?? "", http: http) : nil
        let seventhKey = extraKey(.weatherbit)
        async let weatherbitAnswer = seventhKey != nil
            ? try? WeatherProvider.weatherbitHours(latitude: latitude, longitude: longitude, key: seventhKey ?? "", http: http) : nil
        let base: Result<WeatherDetails, any Error>
        do {
            base = .success(try await openMeteo(latitude: latitude, longitude: longitude, http: http))
        } catch {
            base = .failure(error)
        }
        let known = try? base.get()
        let met = await metAnswer ?? [:]
        let openWeather = await openWeatherAnswer ?? [:]
        let others = await [
            WeatherProvider.weatherAPI: weatherAPIAnswer ?? [:], .pirateWeather: pirateAnswer ?? [:], .tomorrow: tomorrowAnswer ?? [:],
            .visualCrossing: visualCrossingAnswer ?? [:], .weatherbit: weatherbitAnswer ?? [:],
        ]
        guard let answer = await forecaAnswer,
            var foreca = WeatherDetails(foreca: answer, timeZone: known?.timeZone ?? .current, now: now)
        else { return try base.get().averaged(with: nil, met: met, openWeather: openWeather, others: others) }
        foreca.airQuality = known?.airQuality
        let air = Dictionary((known?.hours ?? []).map { ($0.start, $0.airQuality) }, uniquingKeysWith: { first, _ in first })
        for index in foreca.hours.indices { foreca.hours[index].airQuality = air[foreca.hours[index].start].flatMap { $0 } }
        return chosen == .foreca ? foreca : foreca.averaged(with: known, met: met, openWeather: openWeather, others: others)
    }

    /// Simge, gün doğumu gibi ortalaması olmayanlar bu tahminden kalır.
    func averaged(
        with other: WeatherDetails?, met: [Date: Weather], openWeather: [Date: Weather] = [:], others: [WeatherProvider: [Date: Weather]] = [:]
    ) -> WeatherDetails {
        var result = self
        func mean(_ values: Double?...) -> Double? { WeatherProvider.mean(values) }
        func mean(_ values: Int?...) -> Int? { WeatherProvider.mean(values.map { $0.map(Double.init) }).map { Int($0.rounded()) } }
        var (usesMet, usesOpenWeather) = (false, false)
        var used = Set<WeatherProvider>()
        if let other {
            result.feelsLike = mean(feelsLike, other.feelsLike)
            result.humidity = mean(humidity, other.humidity)
            result.gust = mean(gust, other.gust)
            result.pressure = mean(pressure, other.pressure)
            result.visibility = mean(visibility, other.visibility)
            result.uv = mean(uv, other.uv)
            result.clouds = mean(clouds, other.clouds)
            result.dewPoint = mean(dewPoint, other.dewPoint)
            if rainRates.isEmpty { result.rainRates = other.rainRates }
        }
        let otherHours = Dictionary((other?.hours ?? []).map { ($0.start, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, hour) in hours.enumerated() {
            let match = otherHours[hour.start]
            let metHour = met[hour.start]
            let openWeatherHour = openWeather[hour.start]
            if metHour != nil { usesMet = true }
            if openWeatherHour != nil { usesOpenWeather = true }
            let otherSources = others.compactMapValues { $0[hour.start] }
            used.formUnion(otherSources.keys)
            result.hours[index].weather = WeatherProvider.average([hour.weather, match?.weather, metHour, openWeatherHour].compactMap { $0 }
                + otherSources.sorted { $0.key.rawValue > $1.key.rawValue }.map(\.value)) ?? hour.weather
            result.hours[index].chance = mean(hour.chance, match?.chance)
            result.hours[index].gust = mean(hour.gust, match?.gust)
            result.hours[index].feelsLike = mean(hour.feelsLike, match?.feelsLike)
            result.hours[index].uv = mean(hour.uv, match?.uv)
            result.hours[index].rain = mean(hour.rain, match?.rain)
        }
        let winds = ([met, openWeather] + others.values).map { source in hours.first.flatMap { source[$0.start]?.wind } }
        result.wind = WeatherProvider.mean([wind, other?.wind] + winds)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Yarısı geçmiş bir günün en yükseği eksik çıkar, yalnızca bütün saatleri olan gün sayılır.
        func fullDays(_ hours: [Date: Weather]) -> [Date: [Double]] {
            Dictionary(grouping: hours, by: { calendar.startOfDay(for: $0.key) }).mapValues { $0.map(\.value.temperature) }.filter { $0.value.count >= 23 }
        }
        let sourceDays = ([met, openWeather] + others.values).map(fullDays)
        for (index, day) in days.enumerated() {
            let start = calendar.startOfDay(for: day.start)
            let match = other?.days.first { calendar.startOfDay(for: $0.start) == start }
            let sources = sourceDays.compactMap { $0[start] }
            result.days[index].high = WeatherProvider.mean([day.high, match?.high] + sources.map { $0.max() }) ?? day.high
            result.days[index].low = WeatherProvider.mean([day.low, match?.low] + sources.map { $0.min() }) ?? day.low
            result.days[index].feelsHigh = mean(day.feelsHigh, match?.feelsHigh)
            result.days[index].feelsLow = mean(day.feelsLow, match?.feelsLow)
            result.days[index].chance = mean(day.chance, match?.chance)
            result.days[index].rain = mean(day.rain, match?.rain)
            result.days[index].gust = mean(day.gust, match?.gust)
            result.days[index].uv = mean(day.uv, match?.uv)
        }
        result.providers = providers + (other?.providers ?? []) + (usesMet ? [.metNorway] : []) + (usesOpenWeather ? [.openWeather] : [])
            + WeatherProvider.allCases.filter(used.contains)
        return result
    }

    /// İstasyonun ölçtüğü fark ilk saatlere de eklenir, saatler ilerledikçe söner.
    /// `current` verilirse içinde bulunulan saatte saat başının tahmini yerine şimdiki hava yazar.
    public func corrected(by degrees: Double, current: Weather? = nil, now: Date = .now) -> WeatherDetails {
        var result = self
        result.feelsLike = feelsLike.map { $0 + degrees }
        for (index, hour) in hours.enumerated() {
            let change = degrees * exp(-max(0, hour.start.timeIntervalSince(now)) / (4 * 3600))
            let weather = hour.weather
            result.hours[index].weather = Weather(
                temperature: weather.temperature + change, code: weather.code, isDay: weather.isDay, wind: weather.wind)
            result.hours[index].feelsLike = hour.feelsLike.map { $0 + change }
        }
        if let current, let start = hours.first?.start, (0..<3600).contains(now.timeIntervalSince(start)) {
            result.hours[0].weather = current
        }
        // Şu anki derece günün en yükseği ile en düşüğünün dışında kalmasın.
        if let temperature = result.hours.first?.weather.temperature, let today = days.first {
            result.days[0].high = max(today.high, temperature)
            result.days[0].low = min(today.low, temperature)
        }
        return result
    }

    /// Konum yaklaşık iki kilometreye yuvarlanır.
    private static func openMeteo(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> WeatherDetails {
        let place = [URLQueryItem(name: "latitude", value: WeatherProvider.rounded(latitude)),
            URLQueryItem(name: "longitude", value: WeatherProvider.rounded(longitude))]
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
                URLQueryItem(name: "minutely_15", value: "precipitation"), URLQueryItem(name: "forecast_minutely_15", value: "5"),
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
        // Her değer kendinden önceki çeyreğin toplamıdır, ilki geçmiştir.
        rainRates = (answer.minutely_15?.precipitation.dropFirst() ?? []).flatMap { Array(repeating: ($0 ?? 0) * 4, count: 5) }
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
            [tr("Kuzey"), tr("Kuzeydoğu"), tr("Doğu"), tr("Güneydoğu"), tr("Güney"), tr("Güneybatı"), tr("Batı"), tr("Kuzeybatı")][Int(($0 / 45).rounded()) % 8]
        }
    }

    /// Pusuladaki kısa yön, "KKD" gibi.
    public static func compassPoint(_ direction: Double) -> String {
        let names = ["K", "KKD", "KD", "DKD", "D", "DGD", "GD", "GGD", "G", "GGB", "GB", "BGB", "B", "BKB", "KB", "KKB"]
        return names[((Int((direction / 22.5).rounded()) % 16) + 16) % 16]
    }

    public static func uvLevel(_ uv: Double) -> String {
        switch uv.rounded() {
        case ..<3: tr("Düşük")
        case ..<6: tr("Orta")
        case ..<8: tr("Yüksek")
        case ..<11: tr("Çok yüksek")
        default: tr("Aşırı")
        }
    }

    public var airQualityLevel: String? {
        airQuality.map(Self.airQualityLevel)
    }

    public static func airQualityLevel(_ value: Int) -> String {
        switch value {
        case ...20: tr("Çok iyi")
        case ...40: tr("İyi")
        case ...60: tr("Orta")
        case ...80: tr("Kötü")
        case ...100: tr("Çok kötü")
        default: tr("Tehlikeli")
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
        struct Quarters: Decodable { let precipitation: [Double?] }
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
        let minutely_15: Quarters?
    }
}

extension WeatherDetails.Warning.Kind {
    public var title: String {
        switch self {
        case .storm: tr("Fırtına")
        case .wind: tr("Kuvvetli rüzgâr")
        case .hail: tr("Dolu")
        case .thunder: tr("Gök gürültülü fırtına")
        case .downpour: tr("Şiddetli yağmur")
        case .snow: tr("Yoğun kar")
        case .ice: tr("Buzlu yağmur")
        case .frost: tr("Don")
        case .heat: tr("Aşırı sıcak")
        case .fog: tr("Sis")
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
        case .storm: tr("Mümkünse dışarı çıkma, balkondaki eşyaları içeri al.")
        case .wind: tr("Ağaç altında ve tabela yakınında durma.")
        case .hail: tr("Aracını kapalı yere al, dışarıda kalma.")
        case .thunder: tr("Açık alanda ve ağaç altında durma.")
        case .downpour: tr("Su baskını olabilir, alt geçitlerden ve dere kenarından uzak dur.")
        case .snow: tr("Yollar kapanabilir, zincirsiz yola çıkma.")
        case .ice: tr("Yollar çok kaygan olabilir.")
        case .frost: tr("Yollarda buzlanma olabilir.")
        case .heat: tr("Öğle saatlerinde güneşte kalma, bol su iç.")
        case .fog: tr("Araç kullanıyorsan yavaş git.")
        }
    }
}

extension WeatherDetails.Warning {
    /// "Hamle saatte 85 km" veya "En düşük -3°".
    public var measure: String? {
        guard let value else { return nil }
        return switch kind {
        case .storm, .wind: tr("Hamle saatte \(value) km")
        case .downpour: tr("Saatte \(value) mm")
        case .heat: tr("En yüksek \(value)°")
        case .frost: tr("En düşük \(value)°")
        default: nil
        }
    }
}

/// Ayın evresi.
public enum MoonPhase: Int, CaseIterable, Sendable {
    case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent

    public init(at date: Date) {
        // Yeni ay, dolunay ve dördünler yaklaşık bir gün sürer, arası hilal ya da şişkin aydır.
        let quarters = MoonSky(at: date).elongation / 90
        let nearest = quarters.rounded()
        let isExact = abs(quarters - nearest) * 90 <= 6
        self = Self(rawValue: isExact ? Int(nearest) % 4 * 2 : Int(quarters) % 4 * 2 + 1) ?? .new
    }

    public var title: String {
        [tr("Yeni ay"), tr("Hilal"), tr("İlk dördün"), tr("Şişkin ay"), tr("Dolunay"), tr("Şişkin ay"), tr("Son dördün"), tr("Hilal")][rawValue]
    }

    /// Büyüdüğünü ya da küçüldüğünü de söyler.
    public var fullTitle: String {
        switch self {
        case .waxingCrescent: tr("Büyüyen hilal")
        case .waxingGibbous: tr("Büyüyen şişkin ay")
        case .waningGibbous: tr("Küçülen şişkin ay")
        case .waningCrescent: tr("Küçülen hilal")
        case .new, .firstQuarter, .full, .lastQuarter: title
        }
    }

    public var symbol: String {
        [
            "moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
            "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent",
        ][rawValue]
    }
}
