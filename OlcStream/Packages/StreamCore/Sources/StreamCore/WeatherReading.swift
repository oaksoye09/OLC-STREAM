import Foundation

/// Bir yer için alınan hava. Bütün widget'lar aynısını okur, yan yana duranlar farklı derece göstermesin.
public struct WeatherReading: Codable, Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let date: Date
    public let weather: Weather
    public let rain: RainForecast?
    public let details: WeatherDetails?

    public init(latitude: Double, longitude: Double, date: Date, weather: Weather, rain: RainForecast?, details: WeatherDetails?) {
        self.latitude = latitude
        self.longitude = longitude
        self.date = date
        self.weather = weather
        self.rain = rain
        self.details = details
    }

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
