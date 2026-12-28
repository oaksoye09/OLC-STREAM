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
            latitude: 41.03712, longitude: 28.98534, chosen: chosen, keys: [.openWeather: key, .foreca: foreca], http: server)
    }

    @Test func dynamicTakesTheMiddleAnswer() async {
        let server = WeatherServer([
            "api.open-meteo.com": openMeteo, "api.met.no": met, "api.openweathermap.org": openWeather,
        ])
        let report = await current(server, key: " anahtar ")
        #expect(report == .init(provider: .openWeather, weather: Weather(temperature: 5.2, code: 3, isDay: false)))
        let asked = await server.asked
        #expect(asked.count == 3)
        #expect(asked.allSatisfy { $0.contains("41.0&") && $0.contains("29.0") && !$0.contains("41.03") })
    }

    @Test func dynamicFallsBackWhenASourceIsDown() async {
        let report = await current(WeatherServer(["api.met.no": met]))
        #expect(report == .init(provider: .metNorway, weather: Weather(temperature: 6.5, code: 80, isDay: false)))
    }

    @Test func twoAnswersPreferTheFirstSourceAndWithoutAKeyOpenWeatherIsNotAsked() async {
        let server = WeatherServer(["api.open-meteo.com": openMeteo, "api.met.no": met])
        let report = await current(server)
        #expect(report?.provider == .openMeteo)
        #expect(report?.weather.summary == "Karlı")
        #expect(report?.weather.temperatureText == "0°")
        #expect(await server.asked.count == 2)
    }

    @Test func aChosenSourceIsAskedAlone() async {
        let server = WeatherServer(["api.open-meteo.com": openMeteo, "api.met.no": met])
        #expect(await current(server, chosen: .metNorway)?.provider == .metNorway)
        #expect(await server.asked.count == 1)
        #expect(await current(server, chosen: .openWeather) == nil)
    }

    @Test func forecaReadsSymbolsAndNeedsAKey() async {
        let answer = #"{"current":{"time":"2026-12-28T22:27+03:00","symbol":"n432","symbolPhrase":"snow","temperature":-1.6}}"#
        let server = WeatherServer(["weatherapi.foreca.net": answer])
        #expect(await current(server, chosen: .foreca) == nil)
        let report = await current(server, chosen: .foreca, foreca: "anahtar")
        #expect(report == .init(provider: .foreca, weather: Weather(temperature: -1.6, code: 71, isDay: false)))
        // Boylam önce yazılır, anahtar adreste görünmez.
        #expect(await server.asked == ["https://weatherapi.foreca.net/api/v1/current/29.0,41.0?tempunit=C"])
    }
}
