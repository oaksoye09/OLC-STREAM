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

    /// Hava hiç bilinmiyorsa mevsime göre. Yağış uydurulmaz: dışarıda kar yokken kar yağıyor görünürdü.
    public init(month: Int) {
        switch month {
        case 12, 1, 2: self = .cloudy
        case 3...8: self = .clear
        default: self = .leaves
        }
    }

    /// Açılışta yeni hava beklenirken son bilinen hava gösterilir. Eskiyse yağışın sürdüğü bilinmez, bulutlu görünür.
    public init(lastCode: Int?, isRecent: Bool, month: Int) {
        guard let lastCode else {
            self.init(month: month)
            return
        }
        let known = Sky(weatherCode: lastCode)
        self = !isRecent && (known == .rain || known == .snow) ? .cloudy : known
    }
}
