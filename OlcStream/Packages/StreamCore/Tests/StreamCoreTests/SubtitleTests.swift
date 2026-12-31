import Foundation
import Testing

@testable import StreamCore

private struct SubtitleServer: HTTPFetching {
    let answers: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        guard let answer = answers[request.url.path] else { throw SourceError.httpStatus(404) }
        return Data(answer.utf8)
    }
}

struct SubtitleTests {
    private let srt = "1\r\n00:00:01,000 --> 00:00:03,500\r\n<i>Merhaba</i>\r\n{\\an8}dünya\r\n\r\n2\r\n00:01:00,000 --> 00:01:02,000 X1:10\r\nİkinci\r\n\r\n3\r\nbozuk --> 00:02:00,000\r\nYok\r\n"

    @Test func readsCues() {
        let subtitle = Subtitle(srt: srt)
        #expect(subtitle.cues.count == 2)
        #expect(subtitle.text(at: 0.5) == nil)
        #expect(subtitle.text(at: 1) == "Merhaba\ndünya")
        #expect(subtitle.text(at: 3.5) == nil)
        #expect(subtitle.text(at: 61) == "İkinci")
    }

    @Test func listsTurkishFirst() async throws {
        let body = """
            {"subtitles":[{"id":"1","url":"https://s.test/1","lang":"eng"},{"id":"2","url":"https://s.test/2","lang":"fre"},
             {"id":"3","url":"https://s.test/3","lang":"tur","movieReleaseName":"Film.2020"}]}
            """
        let directory = SubtitleDirectory(http: SubtitleServer(answers: ["/subtitles/series/tt1:2:3.json": body, "/3": srt]))
        let options = try await directory.options(imdbID: "tt1", episode: .init(season: 2, number: 3))
        #expect(options.map(\.id) == ["3", "1", "2"])
        #expect(options.first?.release == "Film.2020")
        #expect(try await directory.subtitle(options[0]).cues.count == 2)
    }
}

@Test func preparesSubtitlesForReadingAloud() {
    #expect(Subtitle.spoken("- Merhaba.\n- [kapı çalar] Kim o?") == "Merhaba. Kim o?")
    #expect(Subtitle.spoken("♪ (müzik) ♪").isEmpty)
}
