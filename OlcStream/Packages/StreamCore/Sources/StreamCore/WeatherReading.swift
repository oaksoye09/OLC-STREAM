import Foundation

/// Bir yer için alınan hava. Bütün widget'lar aynısını okur, yan yana duranlar farklı derece göstermesin.
public struct WeatherReading: Codable, Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let date: Date
    public private(set) var weather: Weather
    public let rain: RainForecast?
    public private(set) var details: WeatherDetails?
    /// Uygulamanın gösterdiği derecenin widget'ın bulduğundan farkı. Uygulama kullanıcının kendi kaynaklarını da sorar.
    public private(set) var lead = 0.0
    public private(set) var leadDate: Date?

    public init(latitude: Double, longitude: Double, date: Date, weather: Weather, rain: RainForecast?, details: WeatherDetails?) {
        self.latitude = latitude
        self.longitude = longitude
        self.date = date
        self.weather = weather
        self.rain = rain
        self.details = details
    }

    /// Uygulamanın gösterdiği hava olduğu gibi alınır, aradaki fark sonraki yenilemeler için saklanır.
    public func following(_ app: Weather, from date: Date) -> WeatherReading {
        var copy = self
        copy.lead = app.temperature - (weather.temperature - lead)
        copy.fullLead = copy.lead
        copy.leadDate = date
        copy.weather = app
        copy.details = details?.corrected(by: 0, current: app)
        return copy
    }

    /// Uygulama kapalıyken önceki fark altı saat boyunca azalarak sürer, derece birden değişmez.
    public func carrying(from old: WeatherReading?) -> WeatherReading {
        guard let old, let start = old.leadDate, date >= start else { return self }
        let share = 1 - date.timeIntervalSince(start) / (6 * 3600)
        guard share > 0 else { return self }
        // Saklanan fark o ana kadar azalmış haldir, baştan hesaplanır.
        let degrees = old.fullLead * share
        var copy = self
        copy.fullLead = old.fullLead
        copy.lead = degrees
        copy.leadDate = start
        copy.weather = Weather(temperature: weather.temperature + degrees, code: weather.code, isDay: weather.isDay, wind: weather.wind)
        copy.details = details?.corrected(by: degrees, current: copy.weather)
        return copy
    }

    /// Uygulama açıkken ölçülen ilk fark.
    private var fullLead = 0.0

    private static let turn: TimeInterval = 30 * 60

    /// Widget'lar havayı hep birlikte, saat başında ve buçukta yeniler.
    public static func nextTurn(after date: Date) -> Date {
        Date(timeIntervalSince1970: (floor(date.timeIntervalSince1970 / turn) + 1) * turn)
    }

    /// Aynı yarım saatin içinde alındı.
    public func isCurrent(at now: Date) -> Bool { date <= now && Self.nextTurn(after: date) > now }

    /// Yeni hava alınamazsa iki saate kadar eldeki gösterilir.
    public func isUsable(at now: Date) -> Bool { date <= now && now.timeIntervalSince(date) < 2 * 3600 }

    /// İlçenin merkezi ile telefonun yeri aynı hava sayılır, on kilometreye kadar.
    public func isNear(latitude: Double, longitude: Double) -> Bool {
        let north = (latitude - self.latitude) * 111.2
        let east = (longitude - self.longitude) * 111.2 * cos(latitude * .pi / 180)
        return (north * north + east * east).squareRoot() < 10
    }
}
