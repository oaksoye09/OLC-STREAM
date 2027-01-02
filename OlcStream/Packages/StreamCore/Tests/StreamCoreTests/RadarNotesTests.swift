import Foundation
import Testing

@testable import StreamCore

@Suite struct RadarNotesTests {
    private func details(_ codes: [Int], gust: Double = 10) throws -> WeatherDetails {
        let json = """
            {"timezone":"Europe/Istanbul","current":{"wind_speed_10m":11.6,"wind_direction_10m":225},
            "hourly":{"time":[1000,4600],"temperature_2m":[5,4],"precipitation_probability":[0,0],"weather_code":\(codes),"is_day":[1,1],"wind_speed_10m":[10,10],"wind_gusts_10m":[10,\(gust)],"apparent_temperature":[2,1],"uv_index":[1,0]},
            "daily":{"time":[],"weather_code":[],"temperature_2m_max":[],"temperature_2m_min":[],"precipitation_probability_max":[],"precipitation_sum":[],"wind_gusts_10m_max":[],"uv_index_max":[],"apparent_temperature_max":[],"apparent_temperature_min":[],"sunrise":[],"sunset":[]}}
            """
        return try WeatherDetails(data: Data(json.utf8))
    }

    private func texts(_ codes: [Int], gust: Double = 10, now: Int? = nil, isDry: Bool? = true) throws -> [String] {
        RadarNote.list(
            weather: now.map { Weather(temperature: 5, code: $0, isDay: true) }, details: try details(codes, gust: gust), isDry: isDry,
            now: Date(timeIntervalSince1970: 1200), time: { _ in "05:00" }
        ).map(\.text)
    }

    @Test func calmDay() throws {
        #expect(try texts([0, 1]) == [
            "Şu an yakınında yağış yok", "Rüzgâr saatte 12 km, yönü güneybatı", "24 saat içinde fırtına, dolu, kar ve sis beklenmiyor",
        ])
    }

    @Test func coloursAndWarnings() throws {
        #expect(try texts([0, 61], isDry: false).prefix(2) == ["Yakınında yağış var", "Yağmurlu, 05:00"])
        #expect(try texts([71, 73], now: 71).first == "Şu an karlı")
        #expect(try texts([45, 3]) .contains("Sis, şu an"))
        #expect(try texts([0, 96]).contains("Dolu, 05:00"))
        let storm = try texts([0, 3], gust: 90)
        #expect(storm.contains("Fırtına, 05:00 · Hamle saatte 90 km") && storm.last == "24 saat içinde dolu, kar ve sis beklenmiyor")
        #expect(RadarNote.list(weather: nil, details: nil, isDry: nil, time: { _ in "" }).isEmpty)
    }
}
