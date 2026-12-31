import Foundation

/// Ayın ve güneşin gökteki yeri. Kısa formüllerle hesaplanır (Astronomical Almanac), internet gerekmez.
/// Ayın yeri yarım dereceden, doğuş ve batışı birkaç dakikadan az şaşar.
public struct MoonSky: Equatable, Sendable {
    public struct Spot: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    /// Ayın güneşten uzaklığı, derece. 0 yeni ay, 90 ilk dördün, 180 dolunay.
    public let elongation: Double
    /// Aydınlık bölümü, 0 ile 1 arası.
    public let light: Double
    /// Dünya'nın merkezine uzaklığı, kilometre.
    public let distance: Double
    /// Kuzey kutbu yukarıda duran resmin, gökte göründüğü gibi olması için saat yönünde döneceği açı.
    public let tilt: Double

    public init(at date: Date, spot: Spot? = nil) {
        let moon = Self.moon(at: date)
        let sun = Self.sunLongitude(at: date)
        elongation = Self.turn(moon.longitude - sun)
        light = (1 - Self.cosine(moon.latitude) * Self.cosine(moon.longitude - sun)) / 2
        distance = 6378.14 / Self.sine(moon.parallax)
        let place = Self.equatorial(longitude: moon.longitude, latitude: moon.latitude)
        // Ayın ekseni, tutulum düzleminin kutbuna neredeyse diktir (1,5 derece).
        let axis = Self.arc(
            Self.cosine(66.561) * Self.sine(270 - place.ascension),
            Self.sine(66.561) * Self.cosine(place.declination)
                - Self.cosine(66.561) * Self.sine(place.declination) * Self.cosine(270 - place.ascension))
        guard let spot else {
            tilt = -axis
            return
        }
        let angle = Self.siderealTime(at: date, longitude: spot.longitude) - place.ascension
        let zenith = Self.arc(
            Self.sine(angle),
            Self.sine(spot.latitude) / Self.cosine(spot.latitude) * Self.cosine(place.declination)
                - Self.sine(place.declination) * Self.cosine(angle))
        tilt = zenith - axis
    }

    // MARK: - Doğuş ve batış

    public struct Crossings: Equatable, Sendable {
        public let rise: Date?
        public let set: Date?
    }

    /// Ayın o gün doğduğu ve battığı an. Ay bazı günler hiç doğmaz ya da batmaz.
    public static func moonCrossings(on day: DateInterval, spot: Spot) -> Crossings {
        crossings(on: day) { date in
            let moon = moon(at: date)
            let place = equatorial(longitude: moon.longitude, latitude: moon.latitude)
            // Ayın üst kenarı, havanın ışığı kırması ve Dünya'nın yarıçapı hesaba katılır.
            return altitude(of: place, at: date, spot: spot) - (0.7275 * moon.parallax - 0.567)
        }
    }

    /// Güneşin ufkun `degrees` derece altından geçtiği anlar. -6 ilk ve son ışıklardır.
    public static func sunCrossings(on day: DateInterval, spot: Spot, degrees: Double = -0.833) -> Crossings {
        crossings(on: day) { date in
            altitude(of: equatorial(longitude: sunLongitude(at: date), latitude: 0), at: date, spot: spot) - degrees
        }
    }

    private static func crossings(on day: DateInterval, height: (Date) -> Double) -> Crossings {
        let step: TimeInterval = 600
        var (rise, set): (Date?, Date?)
        var before = height(day.start)
        var time = day.start
        while time < day.end {
            let next = min(time.addingTimeInterval(step), day.end)
            let after = height(next)
            if (before < 0) != (after < 0) {
                let part = before / (before - after)
                let moment = time.addingTimeInterval(next.timeIntervalSince(time) * part)
                if after >= 0 { rise = rise ?? moment } else { set = set ?? moment }
            }
            (time, before) = (next, after)
        }
        return Crossings(rise: rise, set: set)
    }

    /// Ayın güneşten uzaklığının sıradaki `elongation` derece olduğu an. 0 yeni ay, 180 dolunay.
    public static func next(elongation target: Double, after date: Date) -> Date {
        let perDay = 360 / 29.530588853
        var result = date.addingTimeInterval(turn(target - MoonSky(at: date).elongation) / perDay * 86_400)
        for _ in 0..<6 {
            let left = turn(target - MoonSky(at: result).elongation + 180) - 180
            result += left / perDay * 86_400
        }
        // Tam o anda sorulunca bir öncekine düşebilir.
        return result > date ? result : next(elongation: target, after: date.addingTimeInterval(86_400))
    }

    // MARK: - Hesap

    private static func sine(_ degrees: Double) -> Double { sin(degrees * .pi / 180) }
    private static func cosine(_ degrees: Double) -> Double { cos(degrees * .pi / 180) }
    private static func arc(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }

    private static func turn(_ degrees: Double) -> Double {
        let rest = degrees.truncatingRemainder(dividingBy: 360)
        return rest < 0 ? rest + 360 : rest
    }

    /// 1 Ocak 2000 öğleninden beri geçen gün.
    private static func days(_ date: Date) -> Double { (date.timeIntervalSince1970 - 946_728_000) / 86_400 }

    private static func moon(at date: Date) -> (longitude: Double, latitude: Double, parallax: Double) {
        let t = days(date) / 36_525
        func wave(_ size: Double, _ start: Double, _ speed: Double) -> Double { size * sine(start + speed * t) }
        func swing(_ size: Double, _ start: Double, _ speed: Double) -> Double { size * cosine(start + speed * t) }
        var longitude = 218.32 + 481_267.881 * t
        longitude += wave(6.29, 135, 477_198.87)
        longitude -= wave(1.27, 259.3, -413_335.36)
        longitude += wave(0.66, 235.7, 890_534.22)
        longitude += wave(0.21, 269.9, 954_397.74)
        longitude -= wave(0.19, 357.5, 35_999.05)
        longitude -= wave(0.11, 186.5, 966_404.03)
        var latitude = wave(5.13, 93.3, 483_202.02)
        latitude += wave(0.28, 228.2, 960_400.89)
        latitude -= wave(0.28, 318.3, 6_003.15)
        latitude -= wave(0.17, 217.6, -407_332.21)
        var parallax = 0.9508 + swing(0.0518, 135, 477_198.87)
        parallax += swing(0.0095, 259.3, -413_335.36)
        parallax += swing(0.0078, 235.7, 890_534.22)
        parallax += swing(0.0028, 269.9, 954_397.74)
        return (longitude, latitude, parallax)
    }

    private static func sunLongitude(at date: Date) -> Double {
        let days = days(date)
        let anomaly = 357.528 + 0.9856003 * days
        return 280.460 + 0.9856474 * days + 1.915 * sine(anomaly) + 0.02 * sine(2 * anomaly)
    }

    private static func equatorial(longitude: Double, latitude: Double) -> (ascension: Double, declination: Double) {
        let slope = 23.439
        let y = sine(longitude) * cosine(slope) - sine(latitude) / cosine(latitude) * sine(slope)
        let height = sine(latitude) * cosine(slope) + cosine(latitude) * sine(slope) * sine(longitude)
        return (arc(y, cosine(longitude)), asin(height) * 180 / .pi)
    }

    private static func siderealTime(at date: Date, longitude: Double) -> Double {
        turn(280.46062 + 360.98564737 * days(date) + longitude)
    }

    private static func altitude(of place: (ascension: Double, declination: Double), at date: Date, spot: Spot) -> Double {
        let angle = siderealTime(at: date, longitude: spot.longitude) - place.ascension
        let height = sine(spot.latitude) * sine(place.declination) + cosine(spot.latitude) * cosine(place.declination) * cosine(angle)
        return asin(height) * 180 / .pi
    }
}
