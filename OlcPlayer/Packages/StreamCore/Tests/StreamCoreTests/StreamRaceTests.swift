import Foundation
import Testing

@testable import StreamCore

private struct Track: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        let parts = request.url.lastPathComponent.split(separator: ".")[0].split(separator: "-")
        try await Task.sleep(for: .milliseconds(Int(parts[1])!))
        switch parts[0] {
        case "iyi": return Data("#EXTM3U\n".utf8)
        case "sayfa": return Data("<html>".utf8)
        default: throw SourceError.httpStatus(403)
        }
    }
}

struct StreamRaceTests {
    private func winner(_ names: String..., limit: Duration = .seconds(3)) async -> Int? {
        await StreamRace.fastest(among: names.map { URL(string: "https://y.test/\($0)")! }, http: Track(), limit: limit)
    }

    @Test func firstWorkingStreamWins() async {
        #expect(await winner("iyi-900.m3u8", "iyi-100.m3u8", "hata-1.m3u8", "sayfa-1.m3u8") == 1)
    }

    @Test func givesUp() async {
        #expect(await winner("hata-1.m3u8", "sayfa-1.m3u8") == nil)
        #expect(await winner("iyi-1.ts") == nil)
        #expect(await winner("iyi-2000.m3u8", limit: .milliseconds(100)) == nil)
    }
}
