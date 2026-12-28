import Foundation

/// Açılıştaki pencerenin dışında görünen hava.
public enum Sky: Equatable, Sendable {
    case clear, cloudy, rain, snow, leaves

    /// Dünya Meteoroloji Örgütü'nün hava kodundan.
    public init(weatherCode: Int) {
        switch weatherCode {
        case 0...2: self = .clear
        case 51...67, 80...82, 18, 19, 95...99: self = .rain
        case 68, 69, 71...77, 83...86: self = .snow
        default: self = .cloudy
        }
    }

    /// Hava bilinmiyorsa mevsime göre: kışın kar, ilkbaharda yağmur, yazın güneş, sonbaharda yaprak.
    public init(month: Int) {
        switch month {
        case 12, 1, 2: self = .snow
        case 3...5: self = .rain
        case 6...8: self = .clear
        default: self = .leaves
        }
    }
}
