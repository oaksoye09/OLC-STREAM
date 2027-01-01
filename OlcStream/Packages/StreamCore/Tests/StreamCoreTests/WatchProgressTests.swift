import Foundation
import Testing

@testable import StreamCore

@Suite struct WatchProgressTests {
    private let film = MediaItem(id: "f", kind: .movie, name: "Film", categoryID: "1")
    private let series = MediaItem(id: "s", kind: .series, name: "Dizi", categoryID: "1")
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func mark(_ number: Int) -> WatchProgress.EpisodeMark { .init(season: 1, number: number) }

    @Test func filmResumesUntilItIsFinished() {
        var progress = WatchProgress()
        progress.note(film, position: 10, length: 6000)
        #expect(progress.continueWatching.isEmpty)
        progress.note(film, position: 1200, length: 6000)
        #expect(progress.resumePoint(film) == 1195)
        #expect(progress.continueWatching.map(\.item.id) == ["f"])
        progress.note(film, position: 5700, length: 6000)
        #expect(progress.resumePoint(film) == nil)
        #expect(progress.isWatched(film))
        #expect(progress.continueWatching.isEmpty)
    }

    @Test func seriesStaysInTheListWhileThereIsANextEpisode() throws {
        var progress = WatchProgress()
        progress.note(film, position: 600, length: 6000, at: start)
        progress.note(series, episode: mark(1), position: 2400, length: 2500, next: mark(2), at: start + 10)
        #expect(progress.continueWatching.map(\.item.id) == ["s", "f"])
        #expect(progress.latest(of: series)?.next == mark(2))
        progress.note(series, episode: mark(2), position: 2400, length: 2500, at: start + 20)
        #expect(progress.continueWatching.map(\.item.id) == ["f"])
        #expect(progress.isWatched(series, episode: mark(1)))
        progress.setWatched(false, series, episode: mark(1))
        #expect(!progress.isWatched(series, episode: mark(1)))
        let copy = try JSONDecoder().decode(WatchProgress.self, from: JSONEncoder().encode(progress))
        #expect(copy.resumePoint(film) == 595)
    }

    @Test func dismissedItemReturnsWhenWatchedAgain() {
        var progress = WatchProgress()
        progress.note(film, position: 600, length: 6000)
        progress.dismiss(film)
        #expect(progress.continueWatching.isEmpty)
        progress.note(film, position: 700, length: 6000)
        #expect(progress.continueWatching.count == 1)
    }

    @Test func oldItemsAreForgottenByKind() {
        var progress = WatchProgress()
        progress.note(film, position: 600, length: 6000, at: start)
        progress.note(series, episode: mark(1), position: 2400, length: 2500, next: mark(2), at: start)
        progress.note(series, episode: mark(2), position: 600, length: 2500, at: start + 7000)
        let now = start + 7200
        var same = progress
        same.removeAll(.movie, olderThan: RecentChannels.off, now: now)
        same.removeAll(.movie, olderThan: 3, now: now)
        // Yeni bölümü izlenen dizinin eski bölümleri de kalır.
        same.removeAll(.series, olderThan: 1, now: now)
        #expect(same == progress)
        progress.removeAll(.movie, olderThan: 2, now: now)
        #expect(progress.resumePoint(film) == nil)
        #expect(progress.isWatched(series, episode: mark(1)))
        progress.removeAll(.series, olderThan: 1, now: now + 3600)
        #expect(progress.continueWatching.isEmpty && !progress.isWatched(series, episode: mark(1)))
    }
}
