import Foundation
import Testing

@testable import StreamCore

private struct Server: HTTPFetching {
    let metars: String
    let forecast: String

    func data(for request: HTTPRequest) async throws -> Data {
        switch request.url.host {
        case "aviationweather.gov": Data(metars.utf8)
        case "api.open-meteo.com": Data(forecast.utf8)
        default: throw SourceError.unreachable
        }
    }
}

@Suite struct WeatherStationTests {
    private let now = Date(timeIntervalSince1970: 1_798_720_800)

    private func metar(_ name: String, _ temperature: String, latitude: Double, minutesAgo: Double = 30) -> String {
        #"{"icaoId":"X","obsTime":\#(1_798_720_800 - minutesAgo * 60),"temp":\#(temperature),"lat":\#(latitude),"lon":35.0,"elev":6,"name":"\#(name)"}"#
    }

    private func forecast(_ first: Double, _ second: Double) -> String {
        #"{"hourly":{"time":[1798717200,1798720800],"temperature_2m":[\#(first),\#(second)]}}"#
    }

    @Test func correctsTheForecastWithTheNearestMeasurement() async throws {
        let server = Server(metars: "[\(metar("Tarsus/Çukurova Intl, ME, TR", "15", latitude: 37))]", forecast: forecast(12, 14))
        let found = try #require(await WeatherStation.correction(latitude: 37, longitude: 35, http: server, now: now))
        // Ölçüm iki saatin ortasında, tahmin o an 13 diyordu.
        #expect(abs(found.degrees - 2) < 0.01)
        #expect(found.station.name == "Tarsus/Çukurova Havalimanı")
        #expect(found.station.distance == 0)
    }

    @Test func distantStationCountsLess() async throws {
        // 0,36 derece kırk kilometredir.
        let server = Server(metars: "[\(metar("Uzak Arpt", "15", latitude: 37.36))]", forecast: forecast(13, 13))
        let found = try #require(await WeatherStation.correction(latitude: 37, longitude: 35, http: server, now: now))
        #expect(abs(found.degrees - 1) < 0.02)
    }

    @Test func weighsSeveralStations() async throws {
        let metars = "[\(metar("Uzak Arpt", "9", latitude: 37.36)),\(metar("Yakın Arpt", "15", latitude: 37))]"
        let server = Server(metars: metars, forecast: "[\(forecast(12, 12)),\(forecast(12, 12))]")
        let found = try #require(await WeatherStation.correction(latitude: 37, longitude: 35, http: server, now: now))
        #expect(found.station.name == "Yakın Havalimanı")
        #expect(abs(found.degrees - 1) < 0.02)
    }

    @Test(arguments: [("15", 38.0, 30.0), ("15", 37.0, 200.0), ("null", 37.0, 30.0), ("40", 37.0, 30.0)])
    func leavesTheForecastAlone(temperature: String, latitude: Double, minutesAgo: Double) async {
        let server = Server(
            metars: "[\(metar("A", temperature, latitude: latitude, minutesAgo: minutesAgo))]", forecast: forecast(13, 13))
        #expect(await WeatherStation.correction(latitude: 37, longitude: 35, http: server, now: now) == nil)
    }

    @Test func correctionFadesInTheForecast() throws {
        let answer = #"""
            {"timezone":"GMT","current":{"apparent_temperature":8},
             "hourly":{"time":[1798720800,1798735200,1798807200],"temperature_2m":[10,10,10],"weather_code":[0,0,0],"is_day":[1,1,1],
              "precipitation_probability":[],"wind_speed_10m":[],"wind_gusts_10m":[],"apparent_temperature":[],"uv_index":[]},
             "daily":{"time":[1798675200],"weather_code":[0],"temperature_2m_max":[11],"temperature_2m_min":[5],
              "precipitation_probability_max":[],"precipitation_sum":[],"wind_gusts_10m_max":[],"uv_index_max":[],
              "apparent_temperature_max":[],"apparent_temperature_min":[],"sunrise":[],"sunset":[]}}
            """#
        let details = try WeatherDetails(data: Data(answer.utf8)).corrected(by: 2, now: now)
        #expect(details.feelsLike == 10)
        #expect(details.hours.map { ($0.weather.temperature * 10).rounded() / 10 } == [12, 10.7, 10])
        #expect(details.days.first?.high == 12)
    }

    @Test func currentHourShowsTheCurrentWeather() throws {
        let answer = #"""
            {"timezone":"GMT","current":{},
             "hourly":{"time":[1798720800,1798724400],"temperature_2m":[13,11],"weather_code":[0,0],"is_day":[1,0],
              "precipitation_probability":[],"wind_speed_10m":[],"wind_gusts_10m":[],"apparent_temperature":[],"uv_index":[]},
             "daily":{"time":[1798675200],"weather_code":[0],"temperature_2m_max":[15],"temperature_2m_min":[4],
              "precipitation_probability_max":[],"precipitation_sum":[],"wind_gusts_10m_max":[],"uv_index_max":[],
              "apparent_temperature_max":[],"apparent_temperature_min":[],"sunrise":[],"sunset":[]}}
            """#
        let details = try WeatherDetails(data: Data(answer.utf8))
        let current = Weather(temperature: 12, code: 0, isDay: false)
        let shown = details.corrected(by: 0, current: current, now: Date(timeIntervalSince1970: 1_798_723_300))
        #expect(shown.hours.map(\.weather.temperature) == [12, 11])
        #expect(shown.hours.first?.weather.summary == "Açık")
        // Eskimiş tahminin ilk saati şimdiki saat değildir.
        #expect(details.corrected(by: 0, current: current, now: Date(timeIntervalSince1970: 1_798_724_500)).hours == details.hours)
    }

    /// Adana'da 31 Aralık'ta güneş 17.20 ile 17.32 arasında batar.
    @Test func daylightFollowsTheSun() throws {
        let weather = Weather(temperature: 12, code: 0, isDay: true)
        let evening = weather.lit(latitude: 37, longitude: 35.3, at: try Date("2026-12-31T14:42:00Z", strategy: .iso8601))
        #expect(evening.summary == "Açık")
        #expect(evening.symbol == "moon.stars.fill")
        #expect(weather.lit(latitude: 37, longitude: 35.3, at: try Date("2026-12-31T14:00:00Z", strategy: .iso8601)) == weather)
    }

    @Test func readsWeatherAPI() throws {
        let moment = #"{"time_epoch":1798720800,"temp_c":7.5,"is_day":0,"wind_kph":11,"condition":{"code":1183}}"#
        let expected = Weather(temperature: 7.5, code: 61, isDay: false, wind: 11)
        #expect(try WeatherProvider.weatherAPI.weather(from: Data(#"{"current":\#(moment)}"#.utf8)) == expected)
        let hours = #"{"forecast":{"forecastday":[{"hour":[\#(moment)]}]}}"#
        #expect(try WeatherProvider.weatherAPIHours(from: Data(hours.utf8)) == [now: expected])
    }

    @Test func readsPirateWeather() throws {
        let moment = #"{"time":1798720800,"temperature":7.5,"icon":"rain","windSpeed":11,"cloudCover":1}"#
        let daily = #""daily":{"data":[{"sunriseTime":1798690000,"sunsetTime":1798725000}]}"#
        let expected = Weather(temperature: 7.5, code: 61, isDay: true, wind: 11)
        #expect(try WeatherProvider.pirateWeather.weather(from: Data("{\"currently\":\(moment),\(daily)}".utf8)) == expected)
        let hours = "{\"hourly\":{\"data\":[\(moment)]},\(daily)}"
        #expect(try WeatherProvider.pirateHours(from: Data(hours.utf8)) == [now: expected])
    }

    @Test func readsTomorrow() throws {
        // 31 Aralık 12:40 UTC, Adana'da gündüz; 23:00 UTC gece.
        let place = #""location":{"lat":37,"lon":35.3}"#
        let noon = #"{"time":"2026-12-31T12:40:00Z","values":{"temperature":7.5,"weatherCode":4201,"windSpeed":10}}"#
        let night = #"{"time":"2026-12-31T23:00:00Z","values":{"temperature":3,"weatherCode":1000}}"#
        let expected = Weather(temperature: 7.5, code: 65, isDay: true, wind: 36)
        #expect(try WeatherProvider.tomorrow.weather(from: Data("{\"data\":\(noon),\(place)}".utf8)) == expected)
        let hours = try WeatherProvider.tomorrowHours(from: Data("{\"timelines\":{\"hourly\":[\(noon),\(night)]},\(place)}".utf8))
        #expect(hours.values.sorted { $0.temperature > $1.temperature } == [expected, Weather(temperature: 3, code: 0, isDay: false)])
    }

    @Test func readsVisualCrossing() throws {
        // 31 Aralık 12:40 UTC, Adana'da gündüz; 23:00 UTC gece. Sıcaklığı olmayan saat atlanır.
        let noon = #"{"datetimeEpoch":1798720800,"temp":7.5,"windspeed":36,"cloudcover":95,"icon":"wind"}"#
        let night = #"{"datetimeEpoch":1798758000,"temp":3,"windspeed":null,"icon":"thunder-rain"}"#
        let empty = #"{"datetimeEpoch":1798761600,"temp":null,"icon":null}"#
        let json = Data("""
            {"latitude":37,"longitude":35.3,"currentConditions":\(noon),"days":[{"hours":[\(noon),\(night)]},{"hours":[\(empty)]}]}
            """.utf8)
        let expected = Weather(temperature: 7.5, code: 3, isDay: true, wind: 36)
        #expect(try WeatherProvider.visualCrossing.weather(from: json) == expected)
        let hours = try WeatherProvider.visualCrossingHours(from: json)
        #expect(hours.values.sorted { $0.temperature > $1.temperature } == [expected, Weather(temperature: 3, code: 95, isDay: false)])
    }

    @Test func readsWeatherbit() throws {
        let data = Data(#"{"data":[{"ts":1798720800,"temp":7.5,"wind_spd":10,"pod":"d","weather":{"code":751}},{"ts":1798758000,"temp":3,"pod":"n","weather":{"code":610}}]}"#.utf8)
        let expected = Weather(temperature: 7.5, code: 45, isDay: true, wind: 36)
        #expect(try WeatherProvider.weatherbit.weather(from: data) == expected)
        let hours = try WeatherProvider.weatherbitHours(from: data)
        #expect(hours.values.sorted { $0.temperature > $1.temperature } == [expected, Weather(temperature: 3, code: 68, isDay: false)])
        // Süresi biten anahtarın yanıtı ortalamaya girmez.
        #expect(throws: (any Error).self) { try WeatherProvider.weatherbit.weather(from: Data(#"{"error":"API key not valid"}"#.utf8)) }
    }

    @Test func leavesOutTheSourceFarFromTheOthers() {
        #expect(WeatherProvider.steadyMean([10, 11, 20]) == 10.5)
        #expect(WeatherProvider.steadyMean([10, 20]) == 15)
        #expect(WeatherProvider.steadyMean([0, 1, 19, 20]) == 10)
    }
}
