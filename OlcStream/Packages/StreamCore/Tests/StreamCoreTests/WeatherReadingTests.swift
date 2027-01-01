import Foundation
import Testing
@testable import StreamCore

struct WeatherReadingTests {
    private func reading(at seconds: TimeInterval) -> WeatherReading {
        WeatherReading(
            latitude: 39.92, longitude: 32.85, date: Date(timeIntervalSince1970: seconds),
            weather: Weather(temperature: 9.6, code: 2, isDay: false, wind: 7), rain: nil, details: nil)
    }

    @Test func yarimSaattePaylasilir() {
        let found = reading(at: 1_800_000 + 60)
        #expect(WeatherReading.nextTurn(after: Date(timeIntervalSince1970: 1_800_000)) == Date(timeIntervalSince1970: 1_801_800))
        #expect(found.isCurrent(at: Date(timeIntervalSince1970: 1_801_799)))
        #expect(!found.isCurrent(at: Date(timeIntervalSince1970: 1_801_800)))
        #expect(found.isUsable(at: Date(timeIntervalSince1970: 1_801_800)))
        #expect(!found.isUsable(at: Date(timeIntervalSince1970: 1_810_000)))
    }

    @Test func yakinYerAyniHavadir() {
        let found = reading(at: 0)
        #expect(found.isNear(latitude: 39.96, longitude: 32.88))
        #expect(!found.isNear(latitude: 40.05, longitude: 32.85))
        #expect(!found.isNear(latitude: 39.92, longitude: 33.0))
    }

    @Test func kaydedilipOkunur() throws {
        let found = reading(at: 1_800_060)
        #expect(try JSONDecoder().decode(WeatherReading.self, from: JSONEncoder().encode(found)) == found)
    }
}
