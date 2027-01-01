import Foundation

/// IPTV sunucularının, yayını olmayan kanalda gösterdiği "yayın yok" ekranını üstündeki yazıdan tanır.
public enum OffAir {
    private static let phrases = [
        "yayin yok", "yayin bulunm", "yayinimiz yok", "yayinimiz bulunm", "yayin yapmiyor", "yayin yapilmiyor", "yayin yapilmama",
        "kanal kapali", "kanal bakimda", "yayinda degil", "temporarily unavailable", "bakim calismasi", "yayin baslayinca", "yayin basladiginda", "yayin baslamadi",
        "yayin baslamamis", "yayin saatinde acil", "sadece mac saat", "yalnizca mac saat", "mac saatinde aktif", "mac saatlerinde aktif", "yayin kapali", "yayin disi", "mac saatinde acil", "mac yok", "sinyal yok",
        "no signal", "no broadcast", "no event", "no live event", "no stream", "not broadcasting", "off air", "channel offline",
        "currently offline", "stream offline", "stream is offline", "currently unavailable", "event has not started",
        "event will start", "channel will be live", "currently not live",
        // Hesabın kendi sorunu da bu kaynağı izlenmez yapar.
        "aboneliginizin suresi", "abonelik suresi", "hesabinizin suresi", "subscription expired", "subscription has expired", "account expired",
        "account has expired", "max connections", "maximum connections", "too many connections", "baglanti siniri", "baglanti limiti",
    ]

    /// Haber yazısıyla karışmayacak kadar açık olanlar. Uzun açıklaması olan ekranda da aranır.
    private static let clearPhrases = [
        "bu kanalda su an", "yayin su an", "su an yayin yok", "su anda yayin yok", "su an yayin yapmamakta", "su anda yayin yapmamakta",
        "kanal gecici olarak", "this channel is currently", "channel is offline",
    ]

    /// Hiçbir yayının ekranında geçmeyenler. "Ne yapabilirim?" gibi uzun yardım yazıları olan ekranda da aranır.
    private static let surePhrases = [
        "bu kanal su an", "bu kanal sadece mac", "bu kanal yalnizca mac", "bu kanal gecici", "bu kanal yayinda degil", "yayin beklemede", "yayinda gecici bir kesinti", "listeden baska bir kanal",
        "this channel is temporarily", "this channel is currently", "this channel is unavailable", "channel is not available",
        "channel temporarily unavailable",
    ]

    /// IPTV satıcısının müşterisine duyurusu. "IPTV" haberde de geçer, bu yüzden yanında bunlardan ikisi aranır.
    private static let sellerPhrases = [
        "uyari", "duyuru", "dolandiril", "dolandirici", "bize ulas", "ulasabilirsiniz", "iletisim", "destek", "karistirmayin", "markamiz",
        "web sitemiz", "whatsapp", "telegram", "https", "yenileme", "satin al",
    ]

    private static func isSellerNotice(_ text: String) -> Bool {
        let hits = sellerPhrases.count { " \(text)".contains(" \($0)") }
        return hits >= 4 || (hits >= 2 && " \(text) ".contains(" iptv"))
    }

    /// Küçültülmüş gri kareler (0-255) birbirinin aynısı mı. Donmuş, siyah ya da sabit resimli yayın böyle tanınır.
    public static func isStill(_ frames: [[UInt8]]) -> Bool {
        guard frames.count >= 4, let first = frames.first, !first.isEmpty, frames.allSatisfy({ $0.count == first.count }) else { return false }
        return frames.dropFirst().allSatisfy { frame in
            let changes = zip(first, frame).map { abs(Int($0) - Int($1)) }
            return changes.max()! <= 6 && changes.reduce(0, +) <= changes.count
        }
    }

    /// Küçültülmüş kare simsiyah mı. Görüntü yoktur ya da oynatıcı onu çözememiştir.
    public static func isBlack(_ frame: [UInt8]) -> Bool { !frame.isEmpty && frame.allSatisfy { $0 <= 20 } }

    /// - Parameter lines: Görüntüde okunan satırlar.
    public static func isNotice(_ lines: [String]) -> Bool {
        let lines = lines.filter { $0.count > 1 }
        // Haber ve maç ekranında çok yazı olur, bu ekranda birkaç satır vardır.
        guard !lines.isEmpty, lines.count <= 30 else { return false }
        let text = lines.map(plain).joined(separator: " ")
        if surePhrases.contains(where: { " \(text) ".contains(" \($0)") }) { return true }
        if lines.count <= 20, isSellerNotice(text) { return true }
        guard lines.count <= 14 else { return false }
        if clearPhrases.contains(where: { " \(text) ".contains(" \($0)") }) { return true }
        return lines.count <= 8 && phrases.contains { " \(text) ".contains(" \($0)") }
    }

    /// Maç olmayan saatte dönen tanıtımın bir karesi. Yalnızca kanalın adı ya da onunla birlikte site adresi yazar.
    public enum Filler: Sendable { case none, logo, address }

    public static func filler(_ lines: [String]) -> Filler {
        let words = lines.flatMap { plain($0).split(separator: " ").map(String.init) }.filter { $0.count > 1 }
        let names: Set = ["bein", "beln", "sports", "sport", "connect", "beinsports", "belnsports", "beinsport", "com", "tr", "www"]
        guard !words.isEmpty, words.allSatisfy(names.contains) else { return .none }
        return words.contains("com") ? .address : .logo
    }

    /// Tanıtım programların arasında da birkaç saniye görünür, bu yüzden arka arkaya dört bakışta da olması beklenir.
    /// Maçta da köşede logo durur, bu yüzden site adresi en az iki kez görülmelidir.
    public static func isFiller(_ looks: [Filler]) -> Bool {
        let last = looks.suffix(4)
        return last.count == 4 && !last.contains(.none) && last.count { $0 == .address } >= 2
    }

    /// Yazı tanıma Türkçe harfleri şaşırabilir, bu yüzden harfler sadeleştirilir.
    private static func plain(_ text: String) -> String {
        let letters = text.lowercased(with: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        return letters.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ")
    }
}
