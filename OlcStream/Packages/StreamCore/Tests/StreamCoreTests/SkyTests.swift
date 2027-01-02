import Testing

@testable import StreamCore

struct SkyTests {
    @Test func followsWeatherAndSeason() {
        #expect([0, 3, 61, 73, 86, 95].map(Sky.init(weatherCode:)) == [.clear, .cloudy, .rain, .snow, .snow, .rain])
        #expect([1, 4, 7, 10, 12].map(Sky.init(month:)) == [.cloudy, .clear, .clear, .leaves, .cloudy])
    }
}
