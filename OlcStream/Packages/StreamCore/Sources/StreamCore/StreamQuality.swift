/// Sağlayıcının yayının adına yazdığı görüntü kalitesi.
public enum StreamQuality: String, Sendable {
    case standard = "SD"
    case hd = "HD"
    case fullHD = "Full HD"
    case ultraHD = "4K"

    /// "TR: TRT 1 FHD" → Full HD. Adda kalite yazmıyorsa `nil`.
    public init?(name: String) {
        let words = Set(name.plainLetters.searchKey.split { !($0.isLetter || $0.isNumber) }.map(String.init))
        if !words.isDisjoint(with: ["4k", "uhd", "2160p", "2160", "8k", "ultrahd"]) || words.isSuperset(of: ["ultra", "hd"]) {
            self = .ultraHD
        } else if !words.isDisjoint(with: ["fhd", "1080p", "1080i", "1080", "fullhd"]) || words.isSuperset(of: ["full", "hd"]) {
            self = .fullHD
        } else if !words.isDisjoint(with: ["hd", "720p", "720"]) {
            self = .hd
        } else if words.contains("sd") {
            self = .standard
        } else {
            return nil
        }
    }
}

extension String {
    /// Sağlayıcıların kaliteyi yazarken kullandığı süslü harfler.
    private static let fancyLetters: [Character: Character] = [
        "ᴀ": "A", "ʙ": "B", "ᴄ": "C", "ᴅ": "D", "ᴇ": "E", "ꜰ": "F", "ғ": "F", "ʜ": "H", "ᴋ": "K", "ᴘ": "P", "ǫ": "Q", "ʀ": "R",
        "ꜱ": "S", "ᴛ": "T", "ᴜ": "U", "ᴠ": "V", "ᴡ": "W", "ᴰ": "D", "ᴴ": "H", "ᴷ": "K", "ᵁ": "U", "ᴿ": "R", "ᴬ": "A", "ᵂ": "W",
        "ᶠ": "F", "ˢ": "S", "ᵖ": "P", "⁴": "4", "⁸": "8", "⁵": "5", "⁶": "6", "⁰": "0",
        "ɪ": "I", "ɴ": "N", "ᴍ": "M", "ʟ": "L", "ɢ": "G", "ᴏ": "O", "ᴊ": "J", "ʏ": "Y", "ᴢ": "Z",
    ]

    /// "ASPOR ʜᴅ" ve "ASPOR ᴴᴰ" → "ASPOR HD".
    var plainLetters: String {
        // Adların neredeyse tamamında süslü harf yoktur, binlerce kanalda boşuna kopya çıkarılmaz.
        guard contains(where: { Self.fancyLetters[$0] != nil }) else { return self }
        return String(map { Self.fancyLetters[$0] ?? $0 })
    }
}

extension MediaItem {
    public var quality: StreamQuality? { StreamQuality(name: name) }
}
