import Foundation

/// Şu anki hava.
public struct Weather: Equatable, Sendable {
    public let temperature: Double
    /// Dünya Meteoroloji Örgütü'nün hava kodu.
    public let code: Int
    public let isDay: Bool

    public init(temperature: Double, code: Int, isDay: Bool) {
        self.temperature = temperature
        self.code = code
        self.isDay = isDay
    }

    public var temperatureText: String {
        "\(Int(temperature.rounded()))°"
    }

    public var summary: String {
        switch code {
        case 0: "Açık"
        case 1, 2: "Parçalı bulutlu"
        case 3: "Bulutlu"
        case 45, 48: "Sisli"
        case 51...57: "Çisenti"
        case 61...67: "Yağmurlu"
        case 71...77: "Karlı"
        case 80...82: "Sağanak yağışlı"
        case 85, 86: "Kar sağanağı"
        case 95...99: "Gök gürültülü"
        default: ""
        }
    }

    /// SF Symbols adı.
    public var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
}
