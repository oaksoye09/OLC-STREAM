import Foundation
import Testing

@testable import StreamCore

private struct Wikipedia: HTTPFetching {
    let turkish: String
    let english: String

    func data(for request: HTTPRequest) async throws -> Data {
        Data((request.url.host() == "tr.wikipedia.org" ? turkish : english).utf8)
    }
}

@Suite struct ActorPhotosTests {
    @Test func findsPortraitsInBothLanguages() async throws {
        let http = Wikipedia(
            turkish: #"""
                {"query":{"redirects":[{"from":"Jackie Chan","to":"Jackie Chan (oyuncu)"}],"pages":[
                  {"title":"Jackie Chan (oyuncu)","description":"Hong Konglu oyuncu","thumbnail":{"source":"https://a.test/j.jpg"}},
                  {"title":"Heath Ledger","missing":true},
                  {"title":"TRT 1","description":"Türk televizyon kanalı","thumbnail":{"source":"https://a.test/t.png"}}]}}
                """#,
            english: #"""
                {"query":{"pages":[
                  {"title":"Heath Ledger","description":"Australian actor","thumbnail":{"source":"https://a.test/h.jpg"}},
                  {"title":"TRT 1","description":"Turkish TV channel","thumbnail":{"source":"https://a.test/t.png"}}]}}
                """#)
        let found = try await ActorPhotos(http: http).photos(for: ["JACKIE CHAN HD", "Heath Ledger", "TRT 1"])
        #expect(found["JACKIE CHAN HD"]?.absoluteString == "https://a.test/j.jpg")
        #expect(found["Heath Ledger"]?.absoluteString == "https://a.test/h.jpg")
        #expect(found["TRT 1"] == nil)
    }

    @Test func recognisesActorCategories() {
        #expect(ActorPhotos.isActorCategory("M+ | Oyuncular"))
        #expect(ActorPhotos.isActorCategory("OYUNCULAR"))
        #expect(!ActorPhotos.isActorCategory("Çocuk oyunları"))
    }

    @Test func turnsChannelNamesIntoTitles() {
        #expect(ActorPhotos.title("HALUK BİLGİNER FHD") == "Haluk Bilginer")
        #expect(ActorPhotos.title("Robert De Niro") == "Robert De Niro")
    }
}
