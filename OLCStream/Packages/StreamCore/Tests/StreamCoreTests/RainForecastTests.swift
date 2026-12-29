import Foundation
import Testing

@testable import StreamCore

@Suite struct RainForecastTests {
    private let now = Date(timeIntervalSince1970: 1_000_800)

    /// İlk saat 997200, sonrakiler birer saat arayla.
    private func forecast(rain: [Double], chance: [Double?], codes: [Int]) throws -> RainForecast {
        let object: [String: Any] = [
            "hourly": [
                "time": rain.indices.map { 997_200 + $0 * 3600 }, "precipitation": rain,
                "precipitation_probability": chance.map { $0 as Any? ?? NSNull() }, "weather_code": codes,
            ]
        ]
        return try RainForecast(data: JSONSerialization.data(withJSONObject: object), now: now)
    }

    @Test func findsStartOfUpcomingRain() throws {
        let spells = try forecast(rain: [0, 0, 0, 0.5, 1, 0], chance: [0, 0, 10, 60, 90, 20], codes: [1, 1, 3, 61, 61, 3]).spells
        #expect(spells == [.init(start: Date(timeIntervalSince1970: 1_004_400), end: Date(timeIntervalSince1970: 1_011_600), isSnow: false, chance: 90)])
    }

    @Test func hoursStartFromCurrentHour() throws {
        let forecast = try forecast(rain: [0, 0, 0, 0], chance: [90, 80, 20, 40], codes: [1, 1, 1, 1])
        #expect(forecast.hours == [.init(start: now, chance: 20), .init(start: now.addingTimeInterval(3600), chance: 40)])
        #expect(forecast.chance == 40)
    }

    @Test func ignoresUnlikelyAndTinyRain() throws {
        #expect(try forecast(rain: [0, 0, 1, 0.1], chance: [0, 0, 30, 90], codes: [1, 1, 61, 51]).spells.isEmpty)
    }

    @Test func waitCountsDrizzleToo() throws {
        let forecast = try forecast(rain: [0, 0, 0, 0.1], chance: [0, 0, 0, 35], codes: [1, 1, 1, 51])
        #expect(forecast.spells.isEmpty)
        #expect(forecast.spell(at: now)?.chance == 35)
    }

    @Test func waitCountsRainOnlyTheOtherSourceSees() throws {
        let met = #"""
            {"properties":{"timeseries":[
            {"time":"1970-01-12T13:00:00Z","data":{"instant":{"details":{"air_temperature":10}},"next_1_hours":{"summary":{"symbol_code":"lightrain"},"details":{"precipitation_amount":0.2}},"next_6_hours":{"summary":{"symbol_code":"rain"},"details":{"precipitation_amount":3}}}},
            {"time":"1970-01-12T14:00:00Z","data":{"instant":{"details":{"air_temperature":10}},"next_1_hours":{"summary":{"symbol_code":"cloudy"},"details":{"precipitation_amount":0}}}},
            {"time":"1970-01-13T00:00:00Z","data":{"instant":{"details":{"air_temperature":-1}},"next_6_hours":{"summary":{"symbol_code":"snow"},"details":{"precipitation_amount":2}}}}]}}
            """#
        let wet = try WeatherProvider.metWetHours(from: Data(met.utf8))
        #expect(wet.count == 7)
        #expect(wet[now] == false)
        let times = [997_200, 1_000_800, 1_004_400]
        let object: [String: Any] = ["hourly": [
            "time": times, "precipitation": [0, 0, 0], "precipitation_probability": [0, 5, 0], "weather_code": [3, 3, 3],
        ]]
        let data = try JSONSerialization.data(withJSONObject: object)
        let start = now.addingTimeInterval(-1800)
        let forecast = try RainForecast(data: data, otherWetHours: wet, now: start)
        #expect(forecast.spell(at: start) == .init(start: now.addingTimeInterval(-3600), end: now, isSnow: false, chance: 5))
        #expect(forecast.spells.isEmpty)
    }

    @Test func ignoresRainThatHasStarted() throws {
        #expect(try forecast(rain: [1, 1, 1, 0], chance: [90, 90, 90, nil], codes: [61, 61, 61, 3]).spells.isEmpty)
    }

    @Test func tellsHowLongUntilTheRain() throws {
        let forecast = try forecast(rain: [1, 1, 1, 0, 0, 0, 1], chance: [90, 90, 90, 0, 0, 0, 60], codes: [61, 61, 61, 3, 3, 3, 61])
        // Süren yağış, bitince sonraki.
        #expect(forecast.spell(at: now)?.chance == 90)
        let next = try #require(forecast.spell(at: now.addingTimeInterval(3600)))
        #expect(next.chance == 60)
        func wait(_ hours: Double) -> String { RainForecast.wait(from: now, to: now.addingTimeInterval(hours * 3600)) }
        #expect([0.01, 0.7, 1, 3.2, 24, 52].map(wait) == ["5 dk", "45 dk", "1 sa.", "3 sa.", "1 gün", "2 gün 4 sa."])
    }

    @Test func shortBreakIsOneSpellAndSnowIsMarked() throws {
        let spells = try forecast(
            rain: [0, 0, 0, 1, 0, 1, 0, 0, 1], chance: [0, 0, 0, 60, 0, 70, 0, 0, 80], codes: [1, 1, 1, 73, 3, 73, 3, 3, 61]
        ).spells
        #expect(spells.map(\.isSnow) == [true, false])
        #expect(spells.map(\.chance) == [70, 80])
    }
}
