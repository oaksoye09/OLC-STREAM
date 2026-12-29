import Foundation

/// Radyonun yayınla birlikte gönderdiği "Sanatçı - Şarkı" bilgisi.
public struct RadioSong: Hashable, Sendable {
    public let title: String
    /// Radyo yalnızca tek ad gönderdiyse boştur.
    public let artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }

    /// - Parameter isTurkish: Eski Türkçe karakter kodlaması yalnızca Türk radyolarında düzeltilir.
    public init?(streamTitle: String, isTurkish: Bool) {
        let text = Self.repaired(streamTitle, isTurkish: isTurkish).trimmingCharacters(in: .whitespacesAndNewlines)
        // Bazı radyolar şarkı yerine boş ayraç veya site adresi gönderir.
        guard text.contains(where: \.isLetter), !text.lowercased().hasPrefix("http") else { return nil }
        guard !Self.isSlogan(text) else { return nil }
        let parts = text.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count >= 2, !parts[0].isEmpty {
            let title = parts.dropFirst().joined(separator: " - ")
            self.init(title: title.isEmpty ? parts[0] : title, artist: title.isEmpty ? "" : parts[0])
        } else {
            self.init(title: text, artist: "")
        }
    }

    /// Reklam arasında veya sürekli, şarkı yerine gönderilen tanıtım: "Türkiye'nin En Güçlü Sesi - İstanbul'un Sesi".
    private static func isSlogan(_ text: String) -> Bool {
        let key = text.searchKey.replacingOccurrences(of: "’", with: "'")
        return key.hasPrefix("turkiye'nin ") || key.hasPrefix("turkiyenin en ") || key.hasSuffix("'un sesi") || key.hasSuffix("'nin sesi")
    }

    /// Telefon yazıyı Latin-1 sanarak okuyunca bozulan harfleri düzeltir.
    private static func repaired(_ text: String, isTurkish: Bool) -> String {
        guard let bytes = text.data(using: .isoLatin1), bytes.contains(where: { $0 > 127 }) else { return text }
        if let utf8 = String(data: bytes, encoding: .utf8) { return utf8 }
        guard isTurkish else { return text }
        let letters: [Character: Character] = ["þ": "ş", "Þ": "Ş", "ð": "ğ", "Ð": "Ğ", "ý": "ı", "Ý": "İ"]
        return String(text.map { letters[$0] ?? $0 })
    }
}
