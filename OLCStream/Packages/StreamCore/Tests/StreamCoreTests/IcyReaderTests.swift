import Foundation
import Testing

@testable import StreamCore

struct IcyReaderTests {
    private func title(_ text: [UInt8], interval: Int = 5) -> String? {
        let blocks = (text.count + 15) / 16
        let stream = Array(repeating: UInt8(1), count: interval) + [UInt8(blocks)] + text
            + Array(repeating: 0, count: blocks * 16 - text.count)
        var reader = IcyReader(interval: interval)
        for byte in stream {
            if let title = reader?.read(byte) { return title }
        }
        return nil
    }

    @Test func readsTitle() {
        #expect(title(Array("StreamTitle='Sezen Aksu - Gülümse';StreamUrl='x';".utf8)) == "Sezen Aksu - Gülümse")
        #expect(title(Array("StreamTitle='Guns N' Roses - Don't Cry';".utf8)) == "Guns N' Roses - Don't Cry")
        #expect(title(Array("StreamTitle='T".utf8) + [0xFC] + Array("rk';".utf8)) == "Türk")
        #expect(title([]) == "")
        #expect(title(Array("StreamUrl='x';".utf8)) == "")
        #expect(IcyReader(interval: 0) == nil)
    }
}
