import Foundation
import Testing

@testable import StreamCore

struct ProgrammeGuideTests {
    // 2026-12-28 17:00 UTC
    private let now = Date(timeIntervalSince1970: 1_798_477_200)

    private func guide(_ body: String) throws -> ProgrammeGuide {
        try ProgrammeGuide(
            xmltv: Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><tv>\(body)</tv>".utf8),
            window: DateInterval(start: now, duration: 24 * 60 * 60))
    }

    @Test func matchesChannelsByName() throws {
        let guide = try guide(
            """
            <channel id="x1"><display-name>TRT 1 HD</display-name><display-name>TRT Bir</display-name></channel>
            <programme start="20261228210000 +0300" stop="20261228220000 +0300" channel="x1"><title>Dizi &amp; Film</title><title lang="en">Second</title><desc>Özet</desc></programme>
            <programme start="20261228200000 +0300" stop="20261228210000 +0300" channel="x1"><title>Haber</title></programme>
            <programme start="20261220200000 +0300" stop="20261220210000 +0300" channel="x1"><title>Eski</title></programme>
            <programme start="20261228170000" stop="20261228180000" channel="ShowTV.tr"><title>Show</title></programme>
            """)
        let programmes = guide.programmes(for: "TR: TRT 1 FHD", after: now)
        #expect(programmes.map(\.title) == ["Haber", "Dizi & Film"])
        #expect(programmes.first?.start == now)
        #expect(guide.programmes(for: "Show TV", after: now).first?.start == now)
        #expect(guide.programmes(for: "Kanal D", after: now).isEmpty)
        #expect(guide.programmes(for: "TRT 1", after: now + 3600).map(\.title) == ["Dizi & Film"])
        let copy = try JSONDecoder().decode(ProgrammeGuide.self, from: JSONEncoder().encode(guide))
        #expect(copy.programmes(for: "TRT 1", after: now) == programmes)
    }

    @Test func rejectsWebPage() {
        #expect(throws: (any Error).self) {
            try ProgrammeGuide(xmltv: Data("<html><body>404</body></html>".utf8), window: DateInterval(start: now, duration: 60))
        }
    }

    @Test func findsGzipBody() {
        let head: [UInt8] = [0x1f, 0x8b, 8, 8, 0, 0, 0, 0, 0, 3] + Array("a.xml".utf8) + [0]
        let body: [UInt8] = Array(repeating: 7, count: 20)
        #expect(Data(head + body + Array(repeating: 1, count: 8)).gzipBody == Data(body))
        #expect(Data("<?xml version=\"1.0\"?><tv></tv>".utf8).gzipBody == nil)
    }
}

struct ChannelMixTests {
    @Test func mixesGroupsAndAccounts() {
        let accounts = [UUID(), UUID()]
        let catalogs = accounts.map { account in
            (
                sourceID: account,
                catalog: Catalog(
                    categories: [
                        MediaCategory(id: "1", name: "Spor"), MediaCategory(id: "2", name: "Haber"),
                        MediaCategory(id: "3", name: "Radyo"),
                    ],
                    items: ["1", "2", "3"].flatMap { category in
                        (1...20).map {
                            MediaItem(id: "\(category)-\($0)", kind: .live, name: "Kanal \(category) \($0)", categoryID: category)
                        }
                    })
            )
        }
        let catalog = Catalog(merging: catalogs)
        let mix = catalog.channelMix(round: 1, count: 12)
        #expect(mix.count == 12)
        #expect(Set(mix.map(\.id)).count == 12)
        #expect(Set(mix.map(\.sourceID)).count == 2)
        #expect(!mix.contains { $0.name.hasPrefix("Kanal 3") })
        #expect(mix.map(\.id) == catalog.channelMix(round: 1, count: 12).map(\.id))
        #expect(mix.map(\.id) != catalog.channelMix(round: 2, count: 12).map(\.id))
        #expect(Catalog(categories: [], items: []).channelMix(round: 1, count: 12).isEmpty)
    }

    @Test func pagesChannelsInOrder() {
        let items = (1...30).map { MediaItem(id: "\($0)", kind: .live, name: "Kanal \($0)", categoryID: "1") }
        let catalog = Catalog(categories: [MediaCategory(id: "1", name: "Spor")], items: items)
        let listed = catalog.sections.flatMap(\.items).map(\.id)
        let pages = (0..<3).map { catalog.channelsInOrder(page: $0, count: 12).map(\.id) }
        #expect(pages.map(\.count) == [12, 12, 6])
        #expect(pages.flatMap { $0 } == listed)
        #expect(catalog.channelsInOrder(page: 3, count: 12).map(\.id) == pages[0])
        #expect(Catalog(categories: [], items: []).channelsInOrder(page: 2, count: 12).isEmpty)
    }
}
