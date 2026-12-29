import Foundation
import Testing

@testable import StreamCore

@Suite struct WeatherDetailsTests {
    private func details(temperatures: String = "5,4", codes: String = "3,3", wind: String = "10,10", gusts: String = "20,20") throws -> WeatherDetails {
        try WeatherDetails(data: Data(Self.forecast(temperatures: temperatures, codes: codes, wind: wind, gusts: gusts).utf8))
    }

    private static func forecast(temperatures: String = "5,4", codes: String = "3,3", wind: String = "10,10", gusts: String = "20,20") -> String {
        """
            {"timezone":"Europe/Istanbul","current":{"apparent_temperature":3.6,"relative_humidity_2m":85,"wind_speed_10m":8.4,"wind_gusts_10m":15,"wind_direction_10m":350,"surface_pressure":1009.8,"visibility":27140,"uv_index":null,"cloud_cover":84,"dew_point_2m":8.1},
            "hourly":{"time":[1000,4600],"temperature_2m":[\(temperatures)],"precipitation_probability":[10,40],"weather_code":[\(codes)],"is_day":[1,0],"wind_speed_10m":[\(wind)],"wind_gusts_10m":[\(gusts)],"apparent_temperature":[2.5,1],"uv_index":[1,0]},
            "daily":{"time":[0],"weather_code":[61],"temperature_2m_max":[13.2],"temperature_2m_min":[7.1],"precipitation_probability_max":[35],"precipitation_sum":[0.7],"wind_gusts_10m_max":[19],"uv_index_max":[0.8],"apparent_temperature_max":[12],"apparent_temperature_min":[5],"sunrise":[100],"sunset":[200]}}
            """
    }

    @Test func readsTheForecast() throws {
        let details = try details()
        #expect(details.feelsLike == 3.6 && details.humidity == 85 && details.pressure == 1010 && details.uv == nil && details.clouds == 84)
        #expect(details.windDirection == "Kuzey")
        #expect(details.hours.map(\.chance) == [40, nil])
        #expect(details.hours.map(\.weather.isDay) == [true, false])
        #expect(details.days.first?.high == 13.2 && details.days.first?.chance == 35)
        #expect(details.warnings.isEmpty)
    }

    @Test func warnsOnlyWhenItMatters() throws {
        let storm = try details(gusts: "20,91").warnings
        #expect(storm.map(\.kind) == [.storm])
        #expect(storm.first?.start == Date(timeIntervalSince1970: 4600))
        #expect(storm.first?.measure == "Hamle saatte 91 km")
        #expect(try details(gusts: "65,20").warnings.map(\.kind) == [.wind])
        #expect(try details(temperatures: "-1,-4", codes: "95,45").warnings.map(\.kind) == [.thunder, .frost, .fog])
        #expect(try details(codes: "96,82").warnings.map(\.kind) == [.hail, .downpour])
        #expect(try details(codes: "95,75").warnings.map(\.kind) == [.thunder, .snow])
        #expect(try details(temperatures: "-1,-4").warnings.first?.measure == "En düşük -4°")
    }

    @Test func hoursTakeTheirOwnAirQuality() async throws {
        struct Server: HTTPFetching {
            let forecast: String
            func data(for request: HTTPRequest) async throws -> Data {
                let isAir = request.url.host == "air-quality-api.open-meteo.com"
                return Data((isAir ? #"{"current":{"european_aqi":43},"hourly":{"time":[4600],"european_aqi":[51]}}"# : forecast).utf8)
            }
        }
        let details = try await WeatherDetails.load(latitude: 37, longitude: 35, http: Server(forecast: Self.forecast()))
        #expect(details.airQuality == 43 && details.airQualityLevel == "Orta")
        #expect(details.hours.map(\.airQuality) == [nil, 51])
    }

    @Test func climateAveragesTheSameMonths() throws {
        let answer = #"{"daily":{"time":["2024-01-01","2024-01-02","2025-01-01","2025-02-01"],"temperature_2m_max":[10,12,14,null],"temperature_2m_min":[2,4,6,1],"precipitation_sum":[5,0,3,1],"sunshine_duration":[3600,7200,null,0]}}"#
        let months = try Climate(data: Data(answer.utf8)).months
        #expect(months == [.init(month: 1, high: 12, low: 4, rain: 4, sun: 1.5)])
    }

    @Test func radarCutsCloseTilesFromTheDeepestOne() throws {
        let answer = #"{"host":"https://radar.test","radar":{"past":[{"time":20,"path":"/b"},{"time":10,"path":"/a"}],"nowcast":[]}}"#
        let radar = try WeatherRadar(data: Data(answer.utf8))
        #expect(radar.frames.map(\.date.timeIntervalSince1970) == [10, 20])
        #expect(radar.frames[1].url(.init(z: 6, x: 38, y: 24))?.absoluteString == "https://radar.test/b/512/6/38/24/2/1_1.png")
        let near = WeatherRadar.Tile(z: 9, x: 307, y: 198).source
        #expect(near.tile == .init(z: 7, x: 76, y: 49))
        #expect(near.x == 0.75 && near.y == 0.5 && near.size == 0.25)
    }

    @Test func moonIsFullOnAKnownNight() throws {
        // 3 Ocak 2026 dolunay, 18 Ocak 2026 yeni ay.
        #expect(MoonPhase(at: try Date("2026-01-03T10:00:00Z", strategy: .iso8601)) == .full)
        #expect(MoonPhase(at: try Date("2026-01-18T20:00:00Z", strategy: .iso8601)) == .new)
    }
}
