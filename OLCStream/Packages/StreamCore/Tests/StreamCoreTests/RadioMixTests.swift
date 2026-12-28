import Foundation
import Testing

@testable import StreamCore

struct RadioMixTests {
    private func station(_ id: String, _ country: String, _ tags: String?) -> RadioStation {
        RadioStation(id: id, name: id, url: URL(string: "https://example.com/\(id)")!, logo: nil, country: country, tags: tags)
    }

    @Test func splitsStationsBetweenGenresAndCountries() {
        let stations = [
            station("de1", "DE", "pop"), station("de2", "DE", "jazz"), station("fr1", "FR", nil),
            station("tr1", "TR", "pop"), station("fr2", "FR", "rock"), station("de3", "DE", nil), station("tr2", "TR", "pop"),
        ]
        let mix = RadioMix(stations)
        #expect(mix.countries.map(\.id) == ["tr1", "de1", "fr1", "de3"])
        #expect(Set(mix.genres.map(\.id)) == ["tr2", "de2", "fr2"])
        #expect(Set(mix.genres).isDisjoint(with: mix.countries))
        #expect(mix.genres.count + mix.countries.count == stations.count)
        #expect(RadioMix([]).genres.isEmpty)
    }
}
