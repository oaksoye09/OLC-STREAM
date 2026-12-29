import Foundation
import Testing

@testable import StreamCore

struct RadioSongTests {
    @Test func splitsArtistAndTitle() {
        #expect(RadioSong(streamTitle: "Ayna - Ceylan", isTurkish: true) == RadioSong(title: "Ceylan", artist: "Ayna"))
        #expect(RadioSong(streamTitle: "Queen - Live - 1986", isTurkish: false) == RadioSong(title: "Live - 1986", artist: "Queen"))
        #expect(RadioSong(streamTitle: "Sabah haberleri", isTurkish: true) == RadioSong(title: "Sabah haberleri", artist: ""))
    }

    @Test func ignoresEmptyTitles() {
        #expect(RadioSong(streamTitle: "", isTurkish: true) == nil)
        #expect(RadioSong(streamTitle: " - ", isTurkish: true) == nil)
        #expect(RadioSong(streamTitle: "https://ornek.test", isTurkish: true) == nil)
    }

    @Test func ignoresStationSlogans() {
        #expect(RadioSong(streamTitle: "Türkiye'nin En Güçlü Sesi - İstanbul'un Sesi", isTurkish: true) == nil)
        #expect(RadioSong(streamTitle: "Türkiye’nin En İyi Müziği", isTurkish: true) == nil)
        #expect(RadioSong(streamTitle: "Barış Manço - Gülpembe", isTurkish: true) != nil)
    }

    @Test func repairsBrokenLetters() throws {
        let misread = try #require(String(data: Data("Tan Taşçı - Gidişat".utf8), encoding: .isoLatin1))
        #expect(RadioSong(streamTitle: misread, isTurkish: false)?.artist == "Tan Taşçı")
        #expect(RadioSong(streamTitle: "Tan Taþçý - Gidiþat", isTurkish: true) == RadioSong(title: "Gidişat", artist: "Tan Taşçı"))
        #expect(RadioSong(streamTitle: "Sigur Rós - Það", isTurkish: false)?.title == "Það")
    }
}

struct ArtistArtworkTests {
    private struct FakeHTTP: HTTPFetching {
        let body: String
        func data(for request: HTTPRequest) async throws -> Data { Data(body.utf8) }
    }

    @Test func findsArtworkFromSongSearch() async {
        let body = """
            {"results":[{"artistName":"Duman","trackName":"Her Şeyi Yak","artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg"}]}
            """
        let artwork = await ArtistArtwork(http: FakeHTTP(body: body)).artwork(for: "Duman", title: "Her Şeyi Yak")
        #expect(artwork?.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/x/600x600bb.jpg")
    }

    @Test func ignoresUnrelatedResults() async {
        let body = """
            {"results":[{"artistName":"Chris Brown","trackName":"Forever","artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg"}]}
            """
        let finder = ArtistArtwork(http: FakeHTTP(body: body))
        #expect(await finder.artwork(for: "Türkiye'nin En Güçlü Sesi", title: "İstanbul'un Sesi") == nil)
        #expect(await finder.artwork(for: "Forever", title: "CHRIS BROWN") != nil)
        #expect(await finder.artwork(for: "Chris Brown feat. Lil Wayne", title: "Loyal") != nil)
    }

    @Test func returnsNilWhenNoResults() async {
        let artwork = await ArtistArtwork(http: FakeHTTP(body: #"{"results":[]}"#)).artwork(for: "Kimse", title: "Hiçbir Şey")
        #expect(artwork == nil)
    }

    @Test func normalizesArtistKey() {
        #expect(ArtistArtwork.key("  SEZEN   aksu ") == "sezen aksu")
    }
}
