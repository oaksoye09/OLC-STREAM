import Foundation

/// Şu anki hava.
public struct Weather: Codable, Equatable, Sendable {
    public let temperature: Double
    /// Dünya Meteoroloji Örgütü'nün hava kodu.
    public let code: Int
    public let isDay: Bool
    /// Ortalama rüzgâr, saatte kilometre. Her kaynak vermez.
    public let wind: Double?

    public init(temperature: Double, code: Int, isDay: Bool, wind: Double? = nil) {
        self.temperature = temperature
        self.code = code
        self.isDay = isDay
        self.wind = wind
    }

    /// Gece mi gündüz mü olduğu güneşin o andaki yerine göre yazılır. Kaynakların bilgisi yarım saat geriden gelebilir.
    public func lit(latitude: Double, longitude: Double, at date: Date = .now) -> Weather {
        Weather(
            temperature: temperature, code: code, isDay: SunPhase.isDay(latitude: latitude, longitude: longitude, at: date), wind: wind)
    }

    public var temperatureText: String {
        "\(Int(temperature.rounded()))°"
    }

    /// Çisenti, yağmur, kar, dolu ya da gök gürültülü yağış.
    public var isWet: Bool { (51...99).contains(code) }

    public var summary: String { condition.summary }

    /// SF Symbols adı.
    public var symbol: String { condition.symbol }

    /// Widget'ın arkasındaki gökyüzü resmi (Widget/Hava). Gökyüzü görünüyorken gün doğumu ve batımının resmi ayrıdır.
    public func pictureName(sun: SunPhase? = nil) -> String {
        if let sun, (0...2).contains(code), ["acik", "parcali", "bulutlu"].contains(condition.picture) {
            return sun == .rising ? "hava-dogum" : "hava-batim"
        }
        return "hava-\(condition.picture)-\(isDay ? "gunduz" : "gece")"
    }

    private var condition: (summary: String, symbol: String, picture: String) {
        let wind = wind ?? 0
        let isSnow = (71...77).contains(code) || code == 85 || code == 86
        // Türkiye'de fırtına uyarısı 8 Beaufort'tan (saatte 62 km) başlar, 6 Beaufort (39 km) kuvvetli rüzgârdır.
        if isSnow, wind >= 39 { return ("Tipi", "wind.snow", "tipi") }
        if wind >= 62, code < 95 { return ("Fırtına", "wind", "firtina") }
        if (0...3).contains(code) {
            if wind >= 39 { return ("Rüzgârlı", "wind", "ruzgar") }
            if temperature <= -5 { return ("Ayaz", "thermometer.snowflake", "buz") }
        }
        return switch code {
        case 0: isDay ? ("Güneşli", "sun.max.fill", "acik") : ("Açık", "moon.stars.fill", "acik")
        case 1: ("Az bulutlu", isDay ? "cloud.sun.fill" : "cloud.moon.fill", "parcali")
        case 2: ("Parçalı bulutlu", isDay ? "cloud.sun.fill" : "cloud.moon.fill", "bulutlu")
        case 3: ("Kapalı", "cloud.fill", "kapali")
        case 7: ("Tozlu", "sun.dust.fill", "toz")
        case 18: ("Fırtına", "wind", "firtina")
        case 19: ("Hortum", "tornado", "firtina")
        case 45: ("Sisli", "cloud.fog.fill", "sis")
        case 48: ("Kırağılı sis", "cloud.fog.fill", "sis")
        case 56, 57, 66, 67: ("Buzlu yağmur", "cloud.sleet.fill", "buz")
        case 51...55: ("Çisenti", "cloud.drizzle.fill", "yagmur")
        case 65: ("Kuvvetli yağmur", "cloud.heavyrain.fill", "saganak")
        case 61...64: ("Yağmurlu", "cloud.rain.fill", "yagmur")
        case 68, 69, 83, 84: ("Sulu kar", "cloud.sleet.fill", "sulukar")
        case 75: ("Yoğun kar", "cloud.snow.fill", "kar")
        case 71...77: ("Karlı", "cloud.snow.fill", "kar")
        case 80...82: ("Sağanak yağışlı", "cloud.heavyrain.fill", "saganak")
        case 85, 86: ("Kar sağanağı", "cloud.snow.fill", "kar")
        case 96, 99: ("Dolu", "cloud.hail.fill", "dolu")
        case 95...98: ("Gök gürültülü", "cloud.bolt.rain.fill", "simsek")
        default: ("", "cloud.fill", "bulutlu")
        }
    }
}

/// Güneş ufka yakınken gün doğumu veya batımı.
public enum SunPhase: Sendable {
    case rising, setting

    /// Güneşin yüksekliği eksi beş ile artı beş derece arasında değilse boştur.
    public init?(latitude: Double, longitude: Double, at date: Date) {
        let sun = Self.sun(latitude: latitude, longitude: longitude, at: date)
        guard abs(sun.height) <= 5 else { return nil }
        self = sin(sun.hour) < 0 ? .rising : .setting
    }

    static func isDay(latitude: Double, longitude: Double, at date: Date) -> Bool {
        // Güneş, ışığı kırıldığı için ufkun biraz altındayken doğar.
        sun(latitude: latitude, longitude: longitude, at: date).height > -0.83
    }

    /// Yükseklik derece, saat açısı radyandır.
    private static func sun(latitude: Double, longitude: Double, at date: Date) -> (height: Double, hour: Double) {
        let radians = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545
        let anomaly = (357.529 + 0.98560028 * days) * radians
        let mean = 280.459 + 0.98564736 * days
        let ecliptic = (mean + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let tilt = 23.439 * radians
        let ascension = atan2(cos(tilt) * sin(ecliptic), cos(ecliptic))
        let declination = asin(sin(tilt) * sin(ecliptic))
        let sidereal = (18.697374558 + 24.06570982441908 * days) * 15
        let hour = (sidereal + longitude) * radians - ascension
        let place = latitude * radians
        let height = asin(sin(place) * sin(declination) + cos(place) * cos(declination) * cos(hour)) / radians
        return (height, hour)
    }
}
