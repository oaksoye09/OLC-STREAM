import Foundation

/// Canlı kanalların sade ana kategorileri. Hesabın kendi kategorileri bunların altında kalır.
public enum LiveGroup: String, CaseIterable, Sendable {
    case national = "Ulusal"
    case sport = "Spor"
    case news = "Haber"
    case movies = "Film ve Dizi"
    case documentary = "Belgesel"
    case kids = "Çocuk"
    case music = "Müzik"
    case radio = "Radyo"
    case abroad = "Yurt Dışı"
    case other = "Diğer"

    private static let stems: [(LiveGroup, [String])] = [
        (.national, ["ulusal", "national"]),
        (.sport, ["spor", "bein", "futbol", "football", "soccer"]),
        (.news, ["haber", "news"]),
        (.movies, ["film", "sinema", "dizi", "movie", "cinema", "series"]),
        (.documentary, ["belgesel", "documentar"]),
        (.kids, ["cocuk", "kids", "cizgi"]),
        (.music, ["muzik", "music"]),
    ]

    private static let countryCodes: Set<String> = [
        "de", "ger", "uk", "gb", "us", "usa", "fr", "nl", "be", "ch", "es", "pt", "ru", "ar", "az", "bg", "ro",
        "pl", "gr", "se", "dk", "ir", "ca", "br", "exyu",
    ]

    private static let countryStems = [
        "yurtdisi", "almanya", "german", "deutsch", "arap", "arab", "avrupa", "europe", "azerbaycan", "azerbaijan",
        "fransa", "france", "french", "hollanda", "netherland", "ingiltere", "english", "ispanya", "spain", "italya",
        "italy", "rusya", "russia", "yunan", "greece", "bulgar", "iran", "balkan",
    ]

    /// Adı birden fazla gruba uyan veya hiçbirine uymayan kategori `other` olur.
    public init(categoryName: String) {
        let key = categoryName.searchKey.replacingOccurrences(of: "yurt disi", with: "yurtdisi")
        let words = key.split { !($0.isLetter || $0.isNumber) }.map(String.init)

        // Radyolar ülkesine bakılmadan tek yerde toplanır.
        if words.contains(where: { $0.hasPrefix("radyo") || $0.hasPrefix("radio") }) {
            self = .radio
            return
        }
        // "DE: Spor" bir spor kategorisi olsa da Türkiye'deki kanallarla karışmaz.
        if words.count > 1, let first = words.first, Self.countryCodes.contains(first) {
            self = .abroad
            return
        }
        if words.contains(where: { word in Self.countryStems.contains { word.hasPrefix($0) } }) {
            self = .abroad
            return
        }
        let matches = Self.stems.filter { _, stems in
            words.contains { word in stems.contains { word.hasPrefix($0) } }
        }
        self = matches.count == 1 ? matches[0].0 : .other
    }
}
