import Foundation

/// Ayrıntı sayfasında saat saat çizilen ölçü.
public enum WeatherMeasure: String, CaseIterable, Identifiable, Hashable, Sendable {
    case temperature = "Sıcaklık"
    case feelsLike = "Hissedilen"
    case rain = "Yağış"
    case wind = "Rüzgâr"
    case humidity = "Nem"
    case dewPoint = "Çiy noktası"
    case uv = "UV"
    case visibility = "Görüş"
    case pressure = "Basınç"
    case clouds = "Bulutluluk"

    public var id: Self { self }

    var field: String {
        switch self {
        case .temperature: "temperature_2m"
        case .feelsLike: "apparent_temperature"
        case .rain: "precipitation"
        case .wind: "wind_speed_10m"
        case .humidity: "relative_humidity_2m"
        case .dewPoint: "dew_point_2m"
        case .uv: "uv_index"
        case .visibility: "visibility"
        case .pressure: "surface_pressure"
        case .clouds: "cloud_cover"
        }
    }

    public func text(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return switch self {
        case .temperature, .feelsLike, .dewPoint: "\(whole)°"
        case .rain: tr("\(((value * 10).rounded() / 10).formatted(.number.locale(AppLanguage.locale))) mm")
        case .wind: tr("\(whole) km/sa")
        case .humidity, .clouds: tr("%\(whole)")
        case .uv: "\(whole)"
        case .visibility: tr("\(whole) km")
        case .pressure: tr("\(whole) hPa")
        }
    }
}

/// Dün, bugün ve sonraki günlerin saatlik ölçüleri. Yalnızca ayrıntı sayfası açılınca Open-Meteo'dan sorulur.
public struct WeatherChart: Equatable, Sendable {
    public struct Point: Equatable, Sendable, Identifiable {
        /// Gün başından beri geçen saat.
        public let id: Int
        public let value: Double
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public var id: Date { start }
        public let start: Date
        var values: [WeatherMeasure: [Point]] = [:]
        /// Ani rüzgâr, rüzgârla aynı ölçekte.
        public internal(set) var gusts: [Point] = []

        public func points(_ measure: WeatherMeasure) -> [Point] { values[measure] ?? [] }

        /// Günün tek sayıyla özeti: yağışta toplam, sıcaklık, rüzgâr ve UV'de en yüksek, ötekilerde ortalama.
        public func summary(_ measure: WeatherMeasure) -> Double? {
            let all = points(measure).map(\.value)
            guard !all.isEmpty else { return nil }
            return switch measure {
            case .rain: all.reduce(0, +)
            case .temperature, .feelsLike, .wind, .uv: all.max()
            case .humidity, .dewPoint, .visibility, .pressure, .clouds: all.reduce(0, +) / Double(all.count)
            }
        }
    }

    public let days: [Day]
    public let timeZone: TimeZone

    /// Konum onda bir dereceye yuvarlanır.
    public static func load(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> WeatherChart {
        func rounded(_ degrees: Double) -> String { String((degrees * 10).rounded() / 10) }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)), URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "hourly", value: (WeatherMeasure.allCases.map(\.field) + ["wind_gusts_10m"]).joined(separator: ",")),
            URLQueryItem(name: "past_days", value: "1"), URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return try WeatherChart(data: await http.data(for: HTTPRequest(url: parts.url!)))
    }

    init(data: Data) throws {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let zone = answer.timezone.flatMap(TimeZone.init(identifier:)) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let times = (answer.hourly["time"] ?? []).map { Date(timeIntervalSince1970: $0 ?? 0) }
        var found: [Date: Day] = [:]
        for (index, time) in times.enumerated() {
            let start = calendar.startOfDay(for: time)
            let hour = calendar.component(.hour, from: time)
            func value(_ field: String) -> Double? {
                guard let list = answer.hourly[field], list.indices.contains(index) else { return nil }
                return list[index]
            }
            var day = found[start] ?? Day(start: start)
            for measure in WeatherMeasure.allCases {
                guard let known = value(measure.field) else { continue }
                day.values[measure, default: []].append(Point(id: hour, value: measure == .visibility ? known / 1000 : known))
            }
            if let gust = value("wind_gusts_10m") { day.gusts.append(Point(id: hour, value: gust)) }
            found[start] = day
        }
        guard !found.isEmpty else { throw URLError(.cannotParseResponse) }
        days = found.values.sorted { $0.start < $1.start }
        timeZone = zone
    }

    private struct Answer: Decodable {
        let timezone: String?
        let hourly: [String: [Double?]]
    }
}
