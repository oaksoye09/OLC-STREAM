import Foundation
import Testing

@testable import StreamCore

private struct RadioServer: HTTPFetching {
    let body: String
    var failingHost: String?

    func data(for request: HTTPRequest) async throws -> Data {
        if request.url.host == failingHost { throw SourceError.unreachable }
        return Data(body.utf8)
    }
}

struct RadioDirectoryTests {
    private let list = """
        [{"stationuuid":"a","name":" Kral FM ","url":"https://r.test/a","url_resolved":"https://r.test/a.m3u8","favicon":"","countrycode":"TR","codec":"AAC"},
         {"stationuuid":"b","name":"KRAL FM","url":"https://r.test/b","countrycode":"TR","codec":"MP3"},
         {"stationuuid":"c","name":"Ogg","url":"https://r.test/c","countrycode":"TR","codec":"OGG"},
         {"stationuuid":"d","name":"Adressiz","url":"","countrycode":"TR","codec":"MP3"}]
        """

    @Test func keepsPlayableStationsOnce() async throws {
        let stations = try await RadioDirectory(http: RadioServer(body: list)).stations(in: "TR")
        #expect(stations.map(\.id) == ["a"])
        #expect(stations.first?.name == "Kral FM")
        #expect(stations.first?.url.absoluteString == "https://r.test/a.m3u8")
        #expect(stations.first?.logo == nil)
    }

    @Test func borrowsLogoFromSameStation() async throws {
        let body = """
            [{"stationuuid":"a","name":"VİRGİN RADYO","url":"https://r.test/a","countrycode":"TR","codec":"MP3","clickcount":9},
             {"stationuuid":"b","name":"Virgin Radio Türkiye","url":"https://r.test/b","favicon":"https://r.test/v.png","countrycode":"TR","codec":"MP3","clickcount":5},
             {"stationuuid":"c","name":"Radyo FM","url":"https://r.test/c","countrycode":"TR","codec":"MP3","clickcount":1}]
            """
        let stations = try await RadioDirectory(http: RadioServer(body: body)).stations(in: "TR")
        #expect(stations.map { $0.logo?.lastPathComponent } == ["v.png", "v.png", nil])
    }

    @Test func limitsCountriesWorldwide() async throws {
        let body = """
            [{"stationuuid":"a","name":"Bir","url":"https://r.test/a","countrycode":"DE","codec":"MP3"},
             {"stationuuid":"b","name":"İki","url":"https://r.test/b","countrycode":"DE","codec":"MP3"},
             {"stationuuid":"c","name":"Üç","url":"https://r.test/c","countrycode":"TR","codec":"MP3"}]
            """
        let stations = try await RadioDirectory(http: RadioServer(body: body)).worldwide(perCountry: 1)
        #expect(stations.map(\.id) == ["a", "c"])
    }

    @Test func triesNextServer() async throws {
        let server = RadioServer(body: list, failingHost: "de1.api.radio-browser.info")
        #expect(try await RadioDirectory(http: server).stations(in: "TR").count == 1)
    }

    @Test func sortsCountries() async throws {
        let body = #"[{"iso_3166_1":"AD","stationcount":6},{"iso_3166_1":"TR","stationcount":788},{"iso_3166_1":"","stationcount":9}]"#
        let countries = try await RadioDirectory(http: RadioServer(body: body)).countries()
        #expect(countries.map(\.code) == ["TR", "AD"])
    }
}

struct RadioGenreTests {
    private static let samples: [(name: String, tags: String, expected: Set<RadioGenre>)] = [
        ("Radyo Seksenler", "1980s,pop", [.eighties, .pop]),
        ("Süper 90'lar", "", [.nineties]),
        ("Kral TÜRKÜ", "", [.turkishFolk]),
        ("Metal", "heavy metal", [.metal, .rock]),
        ("Damar FM", "arabesk fantazi", [.arabesk]),
        ("Joy", "Turkish Pop", [.turkishPop, .pop]),
        ("Popüler FM", "", []),
        ("Radyo", "hip,hop", []),
        ("Abacus.fm Gregorian Chant", "", [.gregorian]),
    ]

    @Test func findsGenres() {
        for sample in Self.samples {
            #expect(RadioGenre.genres(name: sample.name, tags: sample.tags) == sample.expected, "\(sample.name)")
        }
    }

    @Test func listsGenreWorldwide() async throws {
        let body = """
            [{"stationuuid":"a","name":"Az","url":"https://r.test/a","countrycode":"FR","codec":"MP3","tags":"jazz","clickcount":1},
             {"stationuuid":"b","name":"Çok","url":"https://r.test/b","countrycode":"US","codec":"MP3","tags":"smooth jazz","clickcount":9},
             {"stationuuid":"c","name":"Başka","url":"https://r.test/c","countrycode":"US","codec":"MP3","tags":"jazzy","clickcount":20},
             {"stationuuid":"d","name":"Türk caz","url":"https://r.test/d","countrycode":"TR","codec":"MP3","tags":"","clickcount":0}]
            """
        let stations = try await RadioDirectory(http: RadioServer(body: body)).stations(of: .jazz)
        #expect(stations.map(\.id) == ["d", "b", "a"])
    }

    @Test func arabeskLeavesOutMixedStations() {
        func station(_ name: String, _ tags: String) -> RadioStation {
            RadioStation(id: name, name: name, url: URL(string: "https://r.test")!, logo: nil, country: "TR", tags: tags)
        }
        let pure = (1...5).map { station("Radyo \($0)", "arabesk") }
        let mixed = [station("Gurbetçi FM", "turkish arabesque,arabesk,turkish pop"), station("Haber ve maç", "arabesk,haber,spor")]
        // Adında türü yazan radyo etiketine bakılmadan kalır.
        let named = station("Harbi Damar FM", "arabesk,pop")
        #expect(RadioGenre.arabesk.unmixed(pure + mixed + [named]) == pure + [named])
        #expect(RadioGenre.arabesk.unmixed(mixed) == mixed)
        #expect(RadioGenre.jazz.unmixed(mixed) == mixed)
    }

    @Test func readsFavoritesWithoutTags() throws {
        let old = #"{"id":"a","name":"A","url":"https://r.test/a","country":"TR"}"#
        #expect(try JSONDecoder().decode(RadioStation.self, from: Data(old.utf8)).genres.isEmpty)
    }
}

struct TurkishMixTests {
    @Test(arguments: [
        ("SlowTürk", TurkishMix.slow), ("TURKUVAZ ROMANTİK", .slow), ("RADYO 80", .eighties), ("Radyo 2000", .twoThousands), ("Pop90", .nineties), ("Show 90’lar", .nineties),
        ("ALTIN SARKILAR", .nostalgia), ("Pal Nostalji", .nostalgia), ("JoyTürk Rock", .rock), ("BEST RAP", .rap), ("FENOMEN AKUSTIK", .acoustic),
    ])
    func findsMix(name: String, mix: TurkishMix) {
        #expect(TurkishMix.allCases.filter { $0.contains(name) } == [mix])
    }

    @Test(arguments: ["Radyo 90.5", "Rock FM", "Grapes FM", "Energy 2000", "Power Love"])
    func leavesOutOthers(name: String) {
        #expect(!TurkishMix.allCases.contains { $0.contains(name) })
    }
}

struct RadioCategoryTests {
    @Test(arguments: ["TR | RADYO", "Radyolar", "DE: Radio"])
    func findsAccountRadio(name: String) {
        #expect(LiveGroup(categoryName: name) == .radio)
    }
}
