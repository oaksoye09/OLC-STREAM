import Foundation

/// IPTV sunucularının, yayını olmayan kanalda gösterdiği "yayın yok" ekranını üstündeki yazıdan tanır.
public enum OffAir {
    private static let phrases = [
        "yayin yok", "yayin bulunma", "yayinimiz yok", "yayinimiz bulunma", "yayin baslayinca", "yayin basladiginda", "yayin baslamadi",
        "yayin baslamamis", "yayin saatinde acil", "yayin kapali", "yayin disi", "mac saatinde acil", "mac yok", "sinyal yok",
        "no signal", "no broadcast", "no event", "no live event", "no stream", "not broadcasting", "off air", "channel offline",
        "currently offline", "stream offline", "stream is offline", "currently unavailable", "event has not started",
        "event will start", "channel will be live", "currently not live",
    ]

    /// - Parameter lines: Görüntüde okunan satırlar.
    public static func isNotice(_ lines: [String]) -> Bool {
        let lines = lines.filter { $0.count > 1 }
        // Haber ve maç ekranında çok yazı olur, bu ekranda birkaç satır vardır.
        guard !lines.isEmpty, lines.count <= 8 else { return false }
        let text = lines.map(plain).joined(separator: " ")
        return phrases.contains { " \(text) ".contains(" \($0)") }
    }

    /// Yazı tanıma Türkçe harfleri şaşırabilir, bu yüzden harfler sadeleştirilir.
    private static func plain(_ text: String) -> String {
        let letters = text.lowercased(with: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        return letters.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ")
    }
}
