import Foundation
import Testing

@testable import StreamCore

private actor WeatherServer: HTTPFetching {
    private(set) var asked: [String] = []
    private let answers: [String: String]

    init(_ answers: [String: String]) { self.answers = answers }

    func data(for request: HTTPRequest) async throws -> Data {
        asked.append(request.url.absoluteString)
        guard let answer = answers[request.url.host ?? ""] else { throw SourceError.unreachable }
        return Data(answer.utf8)
    }
}

private let openMeteo = #"{"latitude":41.0,"current":{"time":"2026-12-28T02:30","interval":900,"temperature_2m":-0.4,"weather_code":71,"is_day":0}}"#
private let met = #"{"properties":{"timeseries":[{"time":"2026-01-01T00:00:00Z","data":{"instant":{"details":{"air_temperature":6.5}},"next_1_hours":{"summary":{"symbol_code":"lightrainshowers_night"}}}},{"time":"2999-01-01T00:00:00Z","data":{"instant":{"details":{"air_temperature":30}}}}]}}"#
private let openWeather = #"{"weather":[{"id":803,"icon":"04n"}],"main":{"temp":5.2}}"#

@Suite struct WeatherTests {
    private func current(_ server: WeatherServer, chosen: WeatherProvider? = nil, key: String = "", foreca: String = "") async -> WeatherProvider.Report? {
        await WeatherProvider.current(
            latitude: 41.03712, longitude: 28.98534, chosen: chosen, keys: [.openWeather: key, .foreca: foreca], http: server,
            now: Date(timeIntervalSince1970: 1_798_425_000))
    }

    @Test func dynamicTakesTheAverage() async {
        let server = WeatherServer([
            "api.open-meteo.com": openMeteo, "api.met.no": met, "api.openweathermap.org": openWeather,
        ])
        let report = await current(server, key: " anahtar ")
        #expect(report?.providers == [.openMeteo, .metNorway, .openWeather])
        #expect(abs((report?.weather.temperature ?? 0) - 5.85) < 0.001)
        // İstasyon ölçümü ayrıca sorulur.
        let asked = await server.asked.filter { !$0.contains("aviationweather") }
        #expect(asked.count == 3)
        #expect(asked.allSatisfy { $0.contains("41.04&") && $0.contains("28.98") && !$0.contains("41.037") })
    }

    @Test func dynamicFallsBackWhenASourceIsDown() async {
        let report = await current(WeatherServer(["api.met.no": met]))
        #expect(report == .init(providers: [.metNorway], weather: Weather(temperature: 6.5, code: 80, isDay: false)))
    }

    @Test func twoAnswersPreferTheFirstSourceAndWithoutAKeyOpenWeatherIsNotAsked() async {
        let server = WeatherServer(["api.open-meteo.com": openMeteo, "api.met.no": met])
        let report = await current(server)
        #expect(report?.providers == [.openMeteo, .metNorway])
        #expect(report?.weather.summary == "Karlı")
        #expect(report?.weather.temperatureText == "3°")
        #expect(await server.asked.filter { !$0.contains("aviationweather") }.count == 2)
    }

    @Test func windAndColdChangeTheName() async {
        func name(_ code: Int, wind: Double? = nil, temperature: Double = 10, isDay: Bool = true) -> String {
            let weather = Weather(temperature: temperature, code: code, isDay: isDay, wind: wind)
            return "\(weather.summary) \(weather.pictureName())"
        }
        #expect(name(0) == "Güneşli hava-acik-gunduz")
        #expect(name(0, isDay: false) == "Açık hava-acik-gece")
        #expect(name(3) == "Kapalı hava-kapali-gunduz")
        #expect(name(2, wind: 45) == "Rüzgârlı hava-ruzgar-gunduz")
        #expect(name(61, wind: 70) == "Fırtına hava-firtina-gunduz")
        #expect(name(73, wind: 45) == "Tipi hava-tipi-gunduz")
        #expect(name(95, wind: 70) == "Gök gürültülü hava-simsek-gunduz")
        #expect(name(0, temperature: -9) == "Ayaz hava-buz-gunduz")
        #expect(name(67) == "Buzlu yağmur hava-buz-gunduz")
        #expect(name(99) == "Dolu hava-dolu-gunduz")
        #expect(name(68) == "Sulu kar hava-sulukar-gunduz")
        // Saniyede metre, saatte kilometreye çevrilir.
        let windy = met.replacingOccurrences(of: #""air_temperature":6.5"#, with: #""air_temperature":6.5,"wind_speed":10"#)
        #expect(await current(WeatherServer(["api.met.no": windy]))?.weather.wind == 36)
    }

    @Test func sunIsNearTheHorizonOnlyAtDawnAndDusk() throws {
        // 28 Aralık'ta İstanbul'da güneş 08.27'de doğar, 17.43'te batar (UTC 05.27 ve 14.43).
        func phase(_ time: String) throws -> SunPhase? {
            SunPhase(latitude: 41, longitude: 29, at: try Date("2026-12-28T\(time):00Z", strategy: .iso8601))
        }
        #expect(try phase("05:27") == .rising)
        #expect(try phase("14:43") == .setting)
        #expect(try phase("10:00") == nil)
        #expect(try phase("22:00") == nil)
        let clear = Weather(temperature: 10, code: 0, isDay: true)
        #expect(clear.pictureName(sun: .rising) == "hava-dogum")
        #expect(Weather(temperature: 10, code: 61, isDay: true).pictureName(sun: .setting) == "hava-yagmur-gunduz")
    }

    @Test func daylightMatchesTheAlmanac() throws {
        let turkey = try #require(TimeZone(identifier: "Europe/Istanbul"))
        let date = try Date("2026-12-29T10:00:00Z", strategy: .iso8601)
        // Adana'da 07.51 ve 17.29.
        let light = try #require(Daylight(latitude: 37, longitude: 35.3, on: date, timeZone: turkey))
        #expect(abs(light.sunrise.timeIntervalSince(try Date("2026-12-29T04:51:00Z", strategy: .iso8601))) < 150)
        #expect(abs(light.sunset.timeIntervalSince(try Date("2026-12-29T14:29:00Z", strategy: .iso8601))) < 150)
        #expect(Daylight(latitude: 80, longitude: 20, on: date, timeZone: turkey) == nil)
    }

    @Test func aChosenSourceIsAskedAlone() async {
        let server = WeatherServer(["api.open-meteo.com": openMeteo, "api.met.no": met])
        #expect(await current(server, chosen: .metNorway)?.providers == [.metNorway])
        #expect(await server.asked.count == 1)
        #expect(await current(server, chosen: .openWeather) == nil)
    }

    @Test func forecaReadsSymbolsAndNeedsAKey() async {
        let answer = #"{"current":{"time":"2026-12-28T22:27+03:00","symbol":"n432","symbolPhrase":"snow","temperature":-1.6}}"#
        let server = WeatherServer(["weatherapi.foreca.net": answer])
        #expect(await current(server, chosen: .foreca) == nil)
        let report = await current(server, chosen: .foreca, foreca: "anahtar")
        #expect(report == .init(providers: [.foreca], weather: Weather(temperature: -1.6, code: 71, isDay: false)))
        // Boylam önce yazılır, anahtar adreste görünmez.
        #expect(await server.asked == ["https://weatherapi.foreca.net/api/v1/current/28.98,41.04?tempunit=C"])
    }
}
