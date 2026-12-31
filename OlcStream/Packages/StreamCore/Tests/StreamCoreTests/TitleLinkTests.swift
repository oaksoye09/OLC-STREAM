import Foundation
import Testing

@testable import StreamCore

struct TitleLinkTests {
    @Test func roundTrips() throws {
        let link = TitleLink(id: "tt0133093", kind: .movie)
        #expect(TitleLink(url: try #require(link.url)) == link)
    }

    @Test(arguments: ["olcstream://yapim/live/tt0133093", "olcstream://yapim/movie/..%2Fx", "https://yapim/movie/tt0133093"])
    func rejectsOthers(text: String) throws {
        #expect(TitleLink(url: try #require(URL(string: text))) == nil)
    }
}
