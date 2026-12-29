import Foundation
import Testing

@testable import StreamCore

@Suite struct PlayerToolsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, month: Int = 12) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    @Test func pictureRatios() {
        let (video, screen) = (CGSize(width: 1600, height: 900), CGSize(width: 2000, height: 900))
        #expect(PictureRatio.fit.scale(video: video, screen: screen) == CGSize(width: 1, height: 1))
        #expect(PictureRatio.fill.scale(video: video, screen: screen) == CGSize(width: 1.25, height: 1.25))
        #expect(PictureRatio.stretch.scale(video: video, screen: screen) == CGSize(width: 1.25, height: 1))
        #expect(abs(PictureRatio.standard.scale(video: video, screen: screen).width - 0.75) < 0.001)
        #expect(PictureRatio.fill.scale(video: .zero, screen: screen) == CGSize(width: 1, height: 1))
    }

    @Test func automaticRatioFollowsScreen() {
        let (upright, sideways) = (CGSize(width: 440, height: 956), CGSize(width: 956, height: 440))
        let (film, channel, old) = (CGSize(width: 1920, height: 800), CGSize(width: 1920, height: 1080), CGSize(width: 720, height: 576))
        let none = CGSize(width: 1, height: 1)
        // Sinema görüntüsü yatayda ekranı doldurur, dikeyde bütünüyle görünür.
        #expect(PictureRatio.automatic.scale(video: film, screen: sideways).width > 1.05)
        #expect(PictureRatio.automatic.scale(video: film, screen: upright) == none)
        // Televizyon görüntüsünün altı ve üstü kesilmez.
        #expect(PictureRatio.automatic.scale(video: channel, screen: sideways) == none)
        #expect(PictureRatio.automatic.scale(video: channel, screen: sideways, isFilm: true).width > 1.2)
        #expect(PictureRatio.automatic.scale(video: channel, screen: upright, isFilm: true) == none)
        #expect(PictureRatio.automatic.scale(video: old, screen: CGSize(width: 440, height: 247.5)) == none)
    }

    @Test func statsOfMonth() throws {
        var stats = WatchStats()
        stats.add(600, kind: .movie, name: "Film", at: try date(1, 21), calendar: calendar)
        stats.add(300, kind: .live, name: "Kanal", at: try date(2, 9), calendar: calendar)
        stats.add(900, kind: .live, name: "Kanal", at: try date(4, 9), calendar: calendar)
        stats.add(5000, kind: .live, name: "Eski", at: try date(30, 9, month: 11), calendar: calendar)
        let month = stats.month(of: try date(5, 0), now: try date(5, 12), calendar: calendar)
        #expect(month.days.count == 5)
        #expect(month.total == 1800)
        #expect(month.watchedDays == 3)
        #expect(month.average == 600)
        #expect(month.longestStreak == 2)
        #expect(month.hours[9] == 1200)
        #expect(month.titles.map(\.name) == ["Kanal", "Film"])
        #expect(try JSONDecoder().decode(WatchStats.self, from: JSONEncoder().encode(stats)) == stats)
    }

    @Test func ownSubtitleFiles() throws {
        let vtt = Data("WEBVTT\n\n00:01.500 --> 00:03.000\nMerhaba\n".utf8)
        #expect(Subtitle(file: vtt)?.text(at: 2) == "Merhaba")
        let old = try #require("1\n00:00:01,000 --> 00:00:02,000\nşğı\n".data(using: .windowsCP1254))
        #expect(Subtitle(file: old)?.text(at: 1.5) == "şğı")
        #expect(Subtitle(file: Data("yazı".utf8)) == nil)
    }
}
