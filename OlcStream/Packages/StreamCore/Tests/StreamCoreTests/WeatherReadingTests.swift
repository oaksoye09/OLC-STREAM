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

    @Test func uygulamaninDerecesiSurer() {
        let app = Weather(temperature: 11.6, code: 3, isDay: false)
        let followed = reading(at: 0).following(app, from: Date(timeIntervalSince1970: 0))
        #expect(followed.weather == app)
        #expect(abs(followed.lead - 2) < 0.001)
        // Aynı değer ikinci kez gelirse fark büyümez.
        #expect(abs(followed.following(app, from: .now).lead - 2) < 0.001)
        let later = reading(at: 3 * 3600).carrying(from: followed)
        #expect(abs(later.weather.temperature - 10.6) < 0.001)
        #expect(abs(reading(at: 4.5 * 3600).carrying(from: later).weather.temperature - 10.1) < 0.001)
        #expect(reading(at: 7 * 3600).carrying(from: later).weather.temperature == 9.6)
        #expect(reading(at: 60).carrying(from: reading(at: 0)).weather.temperature == 9.6)
    }

    @Test func kaydedilipOkunur() throws {
        let found = reading(at: 1_800_060)
        #expect(try JSONDecoder().decode(WeatherReading.self, from: JSONEncoder().encode(found)) == found)
    }
}
