import Foundation

/// Güneşin bir yerde doğduğu ve battığı saat, hesapla. Bir iki dakika oynayabilir.
public struct Daylight: Equatable, Sendable {
    public let sunrise: Date
    public let sunset: Date

    /// Güneşin hiç doğmadığı ya da batmadığı kutup günlerinde boştur.
    public init?(latitude: Double, longitude: Double, on date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        calendar.timeZone = .gmt
        guard let start = calendar.date(from: parts) else { return nil }
        let radians = Double.pi / 180
        // Güneşin öğlen durduğu yere göre hesaplanır.
        let noon = start.timeIntervalSince1970 / 86_400 + 0.5 - longitude / 360
        let days = noon + 2_440_587.5 - 2_451_545
        let anomaly = (357.529 + 0.98560028 * days) * radians
        let mean = 280.459 + 0.98564736 * days
        let ecliptic = (mean + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let tilt = 23.439 * radians
        let ascension = atan2(cos(tilt) * sin(ecliptic), cos(ecliptic)) / radians
        let declination = asin(sin(tilt) * sin(ecliptic))
        // Saat ile güneş arasındaki fark, derece.
        let equation = (mean - ascension).remainder(dividingBy: 360)
        let place = latitude * radians
        let half = (sin(-0.833 * radians) - sin(place) * sin(declination)) / (cos(place) * cos(declination))
        guard abs(half) <= 1 else { return nil }
        let transit = (noon - equation / 360) * 86_400
        let length = acos(half) / radians / 360 * 86_400
        sunrise = Date(timeIntervalSince1970: transit - length)
        sunset = Date(timeIntervalSince1970: transit + length)
    }
}
