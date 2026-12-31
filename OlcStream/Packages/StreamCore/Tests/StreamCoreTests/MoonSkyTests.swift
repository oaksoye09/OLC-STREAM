import Foundation
import Testing

@testable import StreamCore

struct MoonSkyTests {
    private let spot = MoonSky.Spot(latitude: 39.93, longitude: 32.86)

    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

    /// Aydınlık oranı ve uzaklık 29 Aralık 2026 için Apple Hava Durumu ile karşılaştırıldı.
    @Test func matchesAKnownNight() throws {
        let now = try date("2026-12-29T20:00:00Z")
        let moon = MoonSky(at: now, spot: spot)
        #expect(abs(moon.light - 0.60) < 0.015)
        #expect(abs(moon.distance - 379_331) < 2_500)
        #expect(MoonPhase(at: now) == .waningGibbous)
        #expect(MoonPhase.daysToFull(from: now) == 24)
    }

    /// Güneş saatleri NOAA formülüyle ayrıca hesaplandı.
    @Test func risesAndSets() throws {
        let day = DateInterval(start: try date("2026-12-29T00:00:00Z"), duration: 86_400)
        let moon = MoonSky.moonCrossings(on: day, spot: spot)
        #expect(abs(try #require(moon.rise).timeIntervalSince(try date("2026-12-29T21:05:00Z"))) < 300)
        #expect(abs(try #require(moon.set).timeIntervalSince(try date("2026-12-29T08:42:00Z"))) < 300)
        let sun = MoonSky.sunCrossings(on: day, spot: spot)
        #expect(abs(try #require(sun.rise).timeIntervalSince(try date("2026-12-29T05:09:00Z"))) < 180)
        #expect(abs(try #require(sun.set).timeIntervalSince(try date("2026-12-29T14:31:00Z"))) < 180)
        let light = MoonSky.sunCrossings(on: day, spot: spot, degrees: -6)
        #expect(abs(try #require(light.rise).timeIntervalSince(try date("2026-12-29T04:39:00Z"))) < 240)
        #expect(abs(try #require(light.set).timeIntervalSince(try date("2026-12-29T15:01:00Z"))) < 240)
    }

    /// 24 Aralık 2026 01.28 UTC dolunay, 9 Aralık 00.52 UTC yeni ay.
    @Test func findsTheNextPhases() throws {
        let start = try date("2026-12-01T00:00:00Z")
        #expect(abs(MoonSky.next(elongation: 180, after: start).timeIntervalSince(try date("2026-12-24T01:28:00Z"))) < 3_600)
        #expect(abs(MoonSky.next(elongation: 0, after: start).timeIntervalSince(try date("2026-12-09T00:52:00Z"))) < 3_600)
        let full = MoonSky.next(elongation: 180, after: start)
        #expect(MoonSky.next(elongation: 180, after: full.addingTimeInterval(60)).timeIntervalSince(full) > 28 * 86_400)
    }

    @Test func namesTheDirection() {
        #expect(WeatherDetails.compassPoint(27) == "KKD")
        #expect(WeatherDetails.compassPoint(359) == "K")
        #expect(WeatherDetails.compassPoint(225) == "GB")
    }
}
