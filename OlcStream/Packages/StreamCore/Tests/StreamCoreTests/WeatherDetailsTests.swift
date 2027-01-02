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
            "minutely_15":{"time":[0,900,1800,2700,3600],"precipitation":[9,0,0.25,null,0]},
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
        // Çeyrekte 0,25 mm, saatte 1 mm hızıdır. Geçmiş çeyrek sayılmaz.
        #expect(details.rainRates.count == 20 && details.rainRates.max() == 1 && details.isRainNear)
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

    @Test func forecaTakesTheForecastAndFallsBack() async throws {
        struct Server: HTTPFetching {
            let answers: [String: String]
            func data(for request: HTTPRequest) async throws -> Data {
                let isForeca = request.url.host == "weatherapi.foreca.net"
                #expect(request.headers["Authorization"] == (isForeca ? "Bearer anahtar" : nil))
                let name = isForeca ? request.url.pathComponents[4] : request.url.host ?? ""
                guard let answer = answers[name] else { throw SourceError.unreachable }
                return Data(answer.utf8)
            }
        }
        let hourly = #"{"forecast":[{"time":"2026-12-29T15:00+03:00","symbol":"d400","temperature":13.4,"windSpeed":12,"relHumidity":87},{"time":"2026-12-29T16:00+03:00","symbol":"n430","temperature":12,"precipProb":66,"precipAccum":0.5}]}"#
        let daily = #"{"forecast":[{"date":"2026-12-29","symbol":"d310","maxTemp":14,"minTemp":5,"precipProb":66,"sunriseEpoch":1798519860}]}"#
        let minutely = #"{"forecast":[{"time":"2026-12-29T15:20+03:00","precipRate":0.4}],"resolution":1}"#
        let now = try Date("2026-12-29T12:20:00Z", strategy: .iso8601)
        let server = Server(answers: ["hourly": hourly, "daily": daily, "minutely": minutely])
        let details = try await WeatherDetails.load(latitude: 37, longitude: 35.3, keys: [.foreca: " anahtar "], http: server, now: now)
        #expect(details.providers == [.foreca] && details.humidity == 87 && details.isRainNear)
        #expect(details.hours.map(\.chance) == [66, nil] && details.hours[0].rain == 0.5)
        #expect(details.hours.map(\.weather.isDay) == [true, false] && details.hours[1].weather.code == 61)
        #expect(details.days.map(\.high) == [14])
        // Foreca yanıt vermezse Open-Meteo'nun tahmini gösterilir.
        let old = Server(answers: ["api.open-meteo.com": Self.forecast()])
        #expect(try await WeatherDetails.load(latitude: 37, longitude: 35.3, keys: [.foreca: "anahtar"], http: old, now: now).providers == [.openMeteo])
    }

    @Test func averagesTheSourcesHourByHour() throws {
        let first = try details(temperatures: "5,4")
        let second = try details(temperatures: "8,6", wind: "20,20", gusts: "40,20")
        let met = [Date(timeIntervalSince1970: 1000): Weather(temperature: 11, code: 3, isDay: true, wind: 30)]
        let average = first.averaged(with: second, met: met)
        #expect(average.hours.map(\.weather.temperature) == [8, 5])
        #expect(average.hours[0].weather.wind == 20 && average.hours[0].gust == 30)
        // Tek saati bilinen gün en yükseği değiştirmez.
        #expect(average.days.first?.high == 13.2)
        #expect(average.providers == [.openMeteo, .openMeteo, .metNorway])
        #expect(first.averaged(with: nil, met: [:]) == first)
    }

    @Test func openWeatherFillsTheHoursBetweenItsSteps() throws {
        let answer = #"{"list":[{"dt":0,"main":{"temp":3},"wind":{"speed":10},"weather":[{"id":800,"icon":"01d"}]},{"dt":10800,"main":{"temp":9},"wind":{"speed":10},"weather":[{"id":500,"icon":"10n"}]}]}"#
        let hours = try WeatherProvider.openWeatherHours(from: Data(answer.utf8))
        #expect((0...3).map { hours[Date(timeIntervalSince1970: Double($0) * 3600)]?.temperature } == [3, 5, 7, 9])
        #expect((0...3).map { hours[Date(timeIntervalSince1970: Double($0) * 3600)]?.code } == [0, 0, 61, 61])
        #expect(hours[Date(timeIntervalSince1970: 3600)]?.wind == 36)
        let first = try details(temperatures: "5,4")
        let extra = [Date(timeIntervalSince1970: 1000): Weather(temperature: 11, code: 3, isDay: true)]
        let average = first.averaged(with: nil, met: [:], openWeather: extra)
        #expect(average.hours.map(\.weather.temperature) == [8, 4])
        #expect(average.providers == [.openMeteo, .openWeather])
    }

    @Test func climateAveragesTheSameMonths() throws {
        let answer = #"{"timezone":"Europe/Berlin","daily":{"time":["2024-01-01","2024-01-02","2025-01-01","2025-02-01"],"temperature_2m_max":[10,12,14,null],"temperature_2m_min":[2,4,6,1],"precipitation_sum":[5,0,3,1],"sunshine_duration":[3600,7200,null,0]}}"#
        let climate = try Climate(data: Data(answer.utf8))
        #expect(climate.timeZone?.identifier == "Europe/Berlin")
        #expect(climate.months == [.init(month: 1, high: 12, low: 4, rain: 4, sun: 1.5)])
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

    @Test func radarLooksAtTheFourNearestTiles() {
        let near = WeatherRadar.Tile.around(latitude: 41, longitude: 29)
        #expect(Set(near.map(\.x)) == [73, 74] && Set(near.map(\.y)) == [47, 48] && near.count == 4)
        // Tarih çizgisinde harita öteki uçtan devam eder.
        #expect(Set(WeatherRadar.Tile.around(latitude: 0, longitude: -179.9).map(\.x)) == [127, 0])
    }

    @Test func readsOneOrSeveralPlaces() throws {
        let one = #"{"current":{"temperature_2m":11,"weather_code":61,"is_day":0,"wind_speed_10m":9},"daily":{"temperature_2m_max":[13],"temperature_2m_min":[null]}}"#
        let place = PlaceWeather(weather: Weather(temperature: 11, code: 61, isDay: false, wind: 9), high: 13, low: nil)
        #expect(try PlaceWeather.read(Data(one.utf8)) == [place])
        #expect(try PlaceWeather.read(Data("[\(one),\(one)]".utf8)) == [place, place])
    }

    @Test func moonLightAndTheNextFullMoon() throws {
        let full = try Date("2026-01-03T10:00:00Z", strategy: .iso8601)
        #expect(MoonPhase.light(at: full) >= 98)
        #expect(MoonPhase.light(at: try Date("2026-01-18T20:00:00Z", strategy: .iso8601)) <= 2)
        #expect((14...16).contains(MoonPhase.daysToFull(from: try Date("2026-01-18T20:00:00Z", strategy: .iso8601))))
        #expect((23...25).contains(MoonPhase.daysToFull(from: try Date("2026-12-29T15:00:00Z", strategy: .iso8601))))
    }

    @Test func saysWhyItFeelsDifferent() throws {
        #expect(try details(temperatures: "8,4").feelsReason == "Olduğundan serin hissettiriyor")
        #expect(try details(temperatures: "4,4").feelsReason == "Gerçek sıcaklığa yakın")
        #expect(try details(temperatures: "1,1").feelsReason == "Nem daha sıcak hissettiriyor")
    }

    @Test func moonIsFullOnAKnownNight() throws {
        // 3 Ocak 2026 dolunay, 18 Ocak 2026 yeni ay.
        #expect(MoonPhase(at: try Date("2026-01-03T10:00:00Z", strategy: .iso8601)) == .full)
        #expect(MoonPhase(at: try Date("2026-01-18T20:00:00Z", strategy: .iso8601)) == .new)
    }
}
