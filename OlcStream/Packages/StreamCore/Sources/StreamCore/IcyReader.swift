import Foundation

/// Shoutcast ve Icecast yayınının içindeki şarkı adını bulur. Sunucu her `interval` bayt sesten sonra
/// uzunluğu 16'nın katı olarak yazılmış bir metin gönderir.
public struct IcyReader {
    private enum Part {
        case sound(left: Int)
        case length
        case text(left: Int)
    }

    private let interval: Int
    private var part: Part
    private var text: [UInt8] = []

    public init?(interval: Int) {
        // Bozuk değer yüzünden megabaytlarca ses indirilmesin.
        guard (1...200_000).contains(interval) else { return nil }
        self.interval = interval
        part = .sound(left: interval)
    }

    /// Metin tamamlanınca şarkı adını verir. Boş ad, radyonun ad göndermediği anlamına gelir.
    public mutating func read(_ byte: UInt8) -> String? {
        switch part {
        case .sound(let left):
            part = left > 1 ? .sound(left: left - 1) : .length
        case .length:
            guard byte > 0 else { return "" }
            part = .text(left: Int(byte) * 16)
        case .text(let left):
            text.append(byte)
            guard left == 1 else {
                part = .text(left: left - 1)
                return nil
            }
            let block = text
            text = []
            part = .sound(left: interval)
            return Self.title(in: block)
        }
        return nil
    }

    private static func title(in block: [UInt8]) -> String {
        let bytes = block.prefix { $0 != 0 }
        // Eski sunucular Latin-1 gönderir, bozulan Türkçe harfleri `RadioSong` düzeltir.
        let text = String(bytes: bytes, encoding: .utf8) ?? String(bytes.map { Character(UnicodeScalar($0)) })
        guard let start = text.range(of: "StreamTitle='") else { return "" }
        let rest = text[start.upperBound...]
        // Adın içinde de kesme işareti olabilir, alan "';" ile biter.
        guard let end = rest.range(of: "';") ?? rest.range(of: "'", options: .backwards) else { return "" }
        return rest[..<end.lowerBound].trimmingCharacters(in: .whitespaces)
    }
}
