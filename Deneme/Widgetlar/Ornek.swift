import Foundation
@testable import StreamCore

/// Widget denemesinin uydurma içeriği. Adlar uzun, dereceler eksi: sığmayan burada belli olsun.
enum Ornek {
    static let now = Date(timeIntervalSince1970: 1_798_812_600)  // 2027-01-01 16:30, Türkiye
    static let zone = TimeZone(identifier: "Europe/Istanbul") ?? .current

    private static let codes = [2, 3, 61, 95, 73, 2, 0, 45]

    private static func hour(_ index: Int) -> WeatherDetails.Hour {
        let start = now.addingTimeInterval(Double(index) * 3600 - 1800)
        let weather = Weather(temperature: -12 - Double(index % 6), code: codes[index % 8], isDay: index < 2 || index > 15, wind: 48)
        var hour = WeatherDetails.Hour(start: start, weather: weather)
        hour.chance = [10, 35, 100, 80][index % 4]
        hour.gust = 104
        hour.feelsLike = -21
        hour.uv = Double(index % 11)
        hour.rain = 12.4
        return hour
    }

    private static func day(_ index: Int, storm: Bool) -> WeatherDetails.Day {
        let start = now.addingTimeInterval((Double(index) * 24 - 16.5) * 3600)
        var day = WeatherDetails.Day(start: start, code: codes[index % 8], high: -10 - Double(index), low: -18 - Double(index))
        day.chance = 100
        day.gust = storm ? 104 : 30
        day.sunrise = start.addingTimeInterval(8.1 * 3600)
        day.sunset = start.addingTimeInterval(17.5 * 3600)
        return day
    }

    static func details(storm: Bool, rain: Bool) -> WeatherDetails {
        let names = [
            "time", "temperature_2m", "weather_code", "is_day", "wind_speed_10m", "precipitation_probability", "wind_gusts_10m", "apparent_temperature",
            "uv_index", "temperature_2m_max", "temperature_2m_min", "apparent_temperature_max", "apparent_temperature_min",
            "precipitation_probability_max", "precipitation_sum", "wind_gusts_10m_max", "uv_index_max", "sunrise", "sunset",
        ]
        let empty = Dictionary(uniqueKeysWithValues: names.map { ($0, [Int]()) })
        let answer: [String: Any] = ["current": [String: Int](), "hourly": empty, "daily": empty, "timezone": "Europe/Istanbul"]
        // Yanıtın biçimi değişirse deneme burada durmalıdır.
        var details = try! WeatherDetails(data: JSONSerialization.data(withJSONObject: answer))
        details.hours = (0..<30).map(hour)
        details.days = (0..<10).map { day($0, storm: storm) }
        details.feelsLike = -21
        details.humidity = 100
        details.wind = 48
        details.gust = 104
        details.direction = 225
        details.uv = 11
        details.airQuality = 118
        if rain { details.rainRates = [0.4, 1.2, 2.8, 4.1, 3.3, 2, 1.1, 0.6, 0, 0, 0, 0] }
        return details
    }

    /// Uyarısı olmayan sıradan bir gün.
    static func mild() -> WeatherDetails {
        var details = details(storm: false, rain: false)
        for index in details.hours.indices {
            let hour = details.hours[index]
            details.hours[index].weather = Weather(temperature: 14 - Double(index % 6), code: 2, isDay: hour.weather.isDay, wind: 12)
            details.hours[index].gust = 20
            details.hours[index].rain = 0
        }
        for index in details.days.indices {
            details.days[index].code = 2
            details.days[index].high = 15 + Double(index)
            details.days[index].low = 4 + Double(index)
            details.days[index].gust = 20
        }
        return details
    }

    /// Yağışın başlamasına kalan saat. Eksiyse yağıyor.
    static func rain(in start: Int, lasting: Int = 9) -> RainForecast? {
        let first = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600
        let times = (0..<168).map { first + Double($0) * 3600 }
        func isWet(_ index: Int) -> Bool { index > start && index <= start + lasting }
        let hourly: [String: Any] = [
            "time": times, "precipitation": times.indices.map { isWet($0) ? 2.0 : 0 },
            "precipitation_probability": times.indices.map { isWet($0) ? 100 : 10 }, "weather_code": times.indices.map { isWet($0) ? 61 : 2 },
        ]
        return (try? JSONSerialization.data(withJSONObject: ["hourly": hourly])).flatMap { try? RainForecast(data: $0, now: now) }
    }

    static let tide = Tide(
        points: (0..<72).map { Tide.Point(date: now.addingTimeInterval(Double($0 - 12) * 3600), height: sin(Double($0) / 12.4 * 2 * .pi) * 1.34) },
        distance: 124)

    static let storm = Storm(
        id: 1, name: "Hinnamnor-Maria", isActive: true, end: nil, wind: 287, latitude: 20, longitude: 130, path: nil)

    static func match(playing: Bool = false, finished: Bool = false) -> SportsMatch {
        SportsMatch(
            id: "1", leagueID: "1", leagueName: "Lig", season: "2026-2027", round: 18,
            start: now.addingTimeInterval(finished ? -5 * 86_400 : playing ? -1800 : 5 * 86_400 + 7200),
            home: .init(id: "a", name: "Wolverhampton Wanderers", badge: nil, score: finished ? 12 : nil),
            away: .init(id: "b", name: "Borussia Mönchengladbach", badge: nil, score: finished ? 10 : nil),
            status: finished ? "FT" : "NS", isPostponed: false, isBasketballGame: false)
    }

    static let team = SportsTeam(id: "a", name: "Wolverhampton Wanderers", badge: nil, color: "#A90432", leagues: [])

    static let station = RadioStation(
        id: "r", name: "Karadeniz Türk Halk Müziği Radyosu 104.8", url: URL(string: "https://ornek.invalid/r")!, logo: nil, country: "TR")
}
