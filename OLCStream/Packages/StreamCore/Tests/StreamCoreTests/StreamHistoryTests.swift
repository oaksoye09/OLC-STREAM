import Foundation
import Testing

@testable import StreamCore

@Suite struct StreamHistoryTests {
    private let sd = MediaItem(id: "sd", kind: .live, name: "SD: Spor 1", categoryID: "1")
    private let hd = MediaItem(id: "hd", kind: .live, name: "Spor 1 720", categoryID: "1")
    private let fullHD = MediaItem(id: "fhd", kind: .live, name: "Spor 1 1080", categoryID: "1")
    private let ultraHD = MediaItem(id: "4k", kind: .live, name: "Spor 1 4K", categoryID: "1")
    private var all: [MediaItem] { [sd, ultraHD, hd, fullHD] }

    private func order(_ history: StreamHistory, at date: Date = .now) -> [String] {
        history.ranked(all, at: date).map(\.id)
    }

    @Test func prefersTheBetterPictureWithoutFavouring4K() {
        #expect(order(StreamHistory()) == ["fhd", "hd", "4k", "sd"])
    }

    @Test func troubledStreamsMoveBackUntilTheyRecover() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var history = StreamHistory()
        history.stalled(fullHD, at: start)
        history.failed(hd, at: start)
        #expect(order(history, at: start) == ["4k", "sd", "fhd", "hd"])
        history.playedWell(fullHD, at: start)
        #expect(order(history, at: start) == ["fhd", "4k", "sd", "hd"])
        #expect(order(history, at: start + 25 * 60 * 60) == ["fhd", "hd", "4k", "sd"])
    }

    @Test func fasterStreamsComeFirst() {
        var history = StreamHistory()
        history.opened(fullHD, after: 9)
        history.opened(sd, after: 1)
        #expect(order(history) == ["sd", "hd", "4k", "fhd"])
        #expect(history.isKnownFast(sd) && !history.isKnownFast(fullHD) && !history.isKnownFast(hd))
        // Tek hızlı açılış yavaşlığı unutturmaz.
        history.opened(fullHD, after: 1)
        #expect(order(history).last == "fhd")
        history.opened(fullHD, after: 1)
        history.opened(fullHD, after: 0.5)
        #expect(order(history).first == "fhd")
    }

    @Test func manualChoiceWinsUntilAutomaticIsPicked() throws {
        var history = StreamHistory()
        history.choose(sd, among: all)
        history.failed(sd)
        history = try JSONDecoder().decode(StreamHistory.self, from: JSONEncoder().encode(history))
        #expect(order(history).first == "sd")
        #expect(history.chosen(among: all)?.id == "sd")
        history.choose(nil, among: all)
        #expect(history.chosen(among: all) == nil)
        #expect(order(history).last == "sd")
    }
}
