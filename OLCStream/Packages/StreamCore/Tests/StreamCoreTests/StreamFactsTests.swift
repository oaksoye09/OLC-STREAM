import Testing

@testable import StreamCore

@Suite struct StreamFactsTests {
    @Test func labels() {
        let facts = StreamFacts(width: 1920, height: 1080, frameRate: 25, video: "H.264", audio: "AAC", bitrate: 4_020_000)
        #expect(facts.labels == ["1920×1080", "25 FPS", "H.264", "AAC", "4,0 Mbps"])
    }

    @Test func unknownsAreLeftOut() {
        #expect(StreamFacts().labels.isEmpty)
        #expect(StreamFacts(frameRate: .nan, bitrate: 32_000).labels == ["32 kbps"])
        #expect(StreamFacts(frameRate: 29.97, bitrate: 96_000).labels == ["30 FPS", "0,1 Mbps"])
        #expect(StreamFacts(frameRate: 26.1).knownRate == 25)
    }

    @Test func measuredRateSettlesOnTheKnownOne() {
        #expect([25.7, 26.2, 24.6, 23.98, 49.2, 15].map { StreamFacts(frameRate: $0).labels } == [["25 FPS"], ["25 FPS"], ["25 FPS"], ["24 FPS"], ["50 FPS"], ["15 FPS"]])
    }

    @Test func codecNames() {
        // Apple kodu büyük baştan, VLC kodu küçük baştan yazar.
        #expect(StreamFacts.name(of: 0x6176_6331) == "H.264")
        #expect(StreamFacts.name(of: 0x3436_3268, isLittleEndian: true) == "H.264")
        #expect(StreamFacts.name(of: 0x6161_6320) == "AAC")
        #expect(StreamFacts.name(of: "ac-3") == "AC-3")
        #expect(StreamFacts.name(of: "pcm") == nil)
    }
}
