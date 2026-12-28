import Foundation

/// 7/24 kanalları. Bunları sağlayıcı kendisi hazırlar, bu yüzden aynı adlı kanal her hesapta başka film oynatır.
enum OwnFilmChannel {
    static func isAllDay(_ name: String) -> Bool {
        // Kanalların çoğu burada elenir, on binlerce adda düzenli ifade yavaştır.
        guard name.utf8.contains(UInt8(ascii: "7")), name.contains("24") else { return false }
        return name.contains(/(^|\D)(7\s?[\/\-]\s?24|24\s?[\/\-]\s?7)(\D|$)/)
    }
}
