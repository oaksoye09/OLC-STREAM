import Foundation
import Testing

@testable import StreamCore

struct FilmsOnAirTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func channel(_ name: String, _ category: String = "a") -> MediaItem {
        MediaItem(id: "\(category)-\(name)", kind: .live, name: name, categoryID: category)
    }

    private func programme(_ title: String, from start: Double, to end: Double) -> Programme {
        Programme(title: title, start: now.addingTimeInterval(start * 60), end: now.addingTimeInterval(end * 60))
    }

    @Test func picksTheFilmPlayingNow() {
        let cinema = channel("Sinema 1")
        let film = programme("Matrix", from: -30, to: 90)
        #expect([programme("Önceki", from: -150, to: -30), film].film(on: cinema, at: now) == film)
        #expect([programme("Fragmanlar", from: -5, to: 20)].film(on: cinema, at: now) == nil)
        #expect([programme("Sinema 1", from: -30, to: 90)].film(on: cinema, at: now) == nil)
        #expect([programme("Canlı Yayın", from: -30, to: 90)].film(on: cinema, at: now) == nil)
        #expect([programme("Yarın", from: 60, to: 180)].film(on: cinema, at: now) == nil)
    }

    @Test func listsCinemaChannelsOnceWithForeignOnesLast() {
        let catalog = Catalog(
            categories: [
                MediaCategory(id: "de", name: "DE: Filme"), MediaCategory(id: "tr", name: "Sinema"), MediaCategory(id: "s", name: "Spor"),
            ],
            items: [
                channel("Sky Cinema", "de"), channel("Sinema TV", "tr"), channel("SİNEMA TV", "s"), channel("Ulusal 1", "tr"),
                channel("MovieSmart", "tr"), channel("CINE YEŞİLÇAM 3 HD", "s"), channel("TR: Bein BOX OFFICE 1", "s"), channel("Box TV", "s"),
            ])
        #expect(catalog.filmChannels().map(\.name) 
            == ["Sinema TV", "MovieSmart", "CINE YEŞİLÇAM 3 HD", "TR: Bein BOX OFFICE 1", "Sky Cinema"])
        #expect(catalog.filmChannels(preferred: [channel("MovieSmart", "tr")], limit: 2).map(\.name) == ["MovieSmart", "Sinema TV"])
    }

    @Test func findsChannelsThatPlayFilmsAllDay() {
        let catalog = Catalog(
            categories: [MediaCategory(id: "f", name: "Sinema"), MediaCategory(id: "s", name: "Spor")],
            items: [
                channel("TR: Eyyvah Eyvah", "f"), channel("Kemal Sunal HD", "f"), channel("7/24 Aksiyon", "f"),
                channel("TR: Yüzüklerin Efendisi 2", "f"), channel("Sinema 1", "f"), channel("FX", "f"), channel("A Spor", "s"),
            ], films: ["Yüzüklerin Efendisi".titleKey])
        #expect(Set(catalog.allDayFilmChannels().map(\.name))
            == ["TR: Eyyvah Eyvah", "Kemal Sunal HD", "7/24 Aksiyon", "TR: Yüzüklerin Efendisi 2"])
    }

    @Test func ranksKnownFilmsByRating() {
        func info(_ id: String, _ rating: Double) -> TitleInfo {
            TitleInfo(
                id: id, kind: .movie, name: id, year: nil, posterURL: nil, backgroundURL: nil, logoURL: nil, rating: rating,
                plot: nil, genres: [], cast: [], runtime: nil, tmdbID: nil, trailerID: nil)
        }
        let on = programme("x", from: -30, to: 90)
        let films = [
            FilmOnAir(channel: channel("1"), programme: on, info: nil),
            FilmOnAir(channel: channel("2"), programme: on, info: info("a", 6)),
            FilmOnAir(channel: channel("3"), programme: on, info: info("b", 8)),
            FilmOnAir(channel: channel("4"), programme: on, info: info("b", 8)),
        ]
        #expect(films.ranked.map(\.channel.name) == ["3", "2", "1"])
    }
}
