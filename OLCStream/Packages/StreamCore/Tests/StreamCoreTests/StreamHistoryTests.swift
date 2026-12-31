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

    /// Adında kalite yazmayan yayının gerçek çözünürlüğü bir kez izlenince öğrenilir.
    @Test func measuredPictureBeatsTheName() {
        let plain = MediaItem(id: "plain", kind: .live, name: "Spor 1", categoryID: "1")
        var history = StreamHistory()
        #expect(history.ranked([plain, hd]).map(\.id) == ["hd", "plain"])
        history.showed(plain, height: 1080)
        #expect(history.ranked([hd, plain]).map(\.id) == ["plain", "hd"])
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

    @Test func fastAccountIsKnownForNewChannels() throws {
        let (quick, slow) = (UUID(), UUID())
        func channel(_ id: String, _ source: UUID) -> MediaItem {
            MediaItem(id: id, sourceID: source, kind: .live, name: "Kanal", categoryID: "1")
        }
        var history = StreamHistory()
        #expect(!history.isKnownFast(channel("yeni", quick)))
        history.opened(channel("a", quick), after: 1)
        history.opened(channel("b", slow), after: 6)
        #expect(history.isKnownFast(channel("yeni", quick)) && !history.isKnownFast(channel("yeni", slow)))
        #expect(history.ranked([channel("1", slow), channel("2", quick)]).map(\.id) == ["2", "1"])
        // Hesap ortalaması eklenmeden önceki kayıt da okunur.
        let old = try JSONDecoder().decode(StreamHistory.self, from: Data(#"{"troubles":{},"openings":{"x":1},"chosen":[]}"#.utf8))
        #expect(old != StreamHistory())
    }

    /// En hızlı açılan yayın "yayın yok" ekranı veriyorsa öteki hesap öne geçer.
    @Test func offAirStreamGoesLast() {
        let items = ["a", "b"].map { MediaItem(id: $0, sourceID: UUID(), kind: .live, name: "Kanal", categoryID: "1") }
        var history = StreamHistory()
        history.opened(items[0], after: 1)
        history.opened(items[1], after: 5)
        #expect(history.ranked(items).first?.id == "a")
        history.wentOffAir(items[0])
        #expect(history.ranked(items).first?.id == "b")
        #expect(!history.isKnownFast(items[0]))
    }

    @Test func comparesAccounts() throws {
        let (steady, sharp, fresh) = (UUID(), UUID(), UUID())
        func channel(_ source: UUID) -> MediaItem {
            MediaItem(id: "k", sourceID: source, kind: .live, name: "Kanal", categoryID: "1")
        }
        var history = StreamHistory()
        for _ in 1...4 {
            history.opened(channel(steady), after: 1)
            history.showed(channel(steady), height: 720)
            history.opened(channel(sharp), after: 1)
            history.showed(channel(sharp), height: 1080)
            history.stalled(channel(sharp))
        }
        history.opened(channel(fresh), after: 0.5)
        history = try JSONDecoder().decode(StreamHistory.self, from: JSONEncoder().encode(history))
        #expect(history.record(of: steady).picture == "HD" && history.record(of: sharp).picture == "Full HD")
        #expect(history.record(of: sharp).stalls == 4 && history.record(of: sharp).opened == 4)
        #expect(!history.record(of: fresh).isMeasured)
        let order = AccountRecord.ranked([fresh, sharp, steady].map { (id: $0, record: history.record(of: $0)) }).map(\.id)
        #expect(order == [steady, sharp, fresh])
        history.clearRecords()
        #expect(history.record(of: steady) == AccountRecord())
    }

    @Test func recordsFadeOverTime() {
        var record = AccountRecord()
        record.note(height: 1080)
        for _ in 1...201 { record.noteOpening(after: 2) }
        #expect(record.opened == 100 && record.picture == nil)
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
