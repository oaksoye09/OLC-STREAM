import Testing

@testable import StreamCore

@Suite struct PlainNameTests {
    @Test(arguments: [
        ("TR: Örnek Kanal FHD", "Örnek Kanal"), ("|US| Sample One 4K", "Sample One"), ("[TR] Örnek Film (2020) 1080p", "Örnek Film (2020)"),
        ("TR | Örnek HD [HEVC]", "Örnek"), ("TRT 4K", "TRT 4K"), ("TRT 1 HD", "TRT 1"), ("It", "It"), ("CSI: Miami", "CSI: Miami"),
        ("TR: HD", "HD"), ("HD Spor", "HD Spor"), ("Dune: Part Two", "Dune: Part Two"), ("US Open", "US Open"),
    ])
    func tags(_ name: String, _ plain: String) { #expect(name.withoutTags() == plain) }
}
