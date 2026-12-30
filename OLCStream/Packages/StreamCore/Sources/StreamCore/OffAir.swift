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

    /// Haber yazısıyla karışmayacak kadar açık olanlar. Uzun açıklaması olan ekranda da aranır.
    private static let clearPhrases = [
        "bu kanalda su an", "yayin su an", "su an yayin yok", "su anda yayin yok", "su an yayin yapmamakta", "su anda yayin yapmamakta",
        "kanal gecici olarak", "this channel is currently", "channel is offline",
    ]

    /// - Parameter lines: Görüntüde okunan satırlar.
    public static func isNotice(_ lines: [String]) -> Bool {
        let lines = lines.filter { $0.count > 1 }
        // Haber ve maç ekranında çok yazı olur, bu ekranda birkaç satır vardır.
        guard !lines.isEmpty, lines.count <= 14 else { return false }
        let text = lines.map(plain).joined(separator: " ")
        if clearPhrases.contains(where: { " \(text) ".contains(" \($0)") }) { return true }
        return lines.count <= 8 && phrases.contains { " \(text) ".contains(" \($0)") }
    }

    /// Yazı tanıma Türkçe harfleri şaşırabilir, bu yüzden harfler sadeleştirilir.
    private static func plain(_ text: String) -> String {
        let letters = text.lowercased(with: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        return letters.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ")
    }
}
