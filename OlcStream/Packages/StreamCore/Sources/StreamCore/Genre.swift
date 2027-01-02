import Foundation

/// Film ve dizi türü. Yalnızca hesabın verdiği tür veya kategori adından okunur, tahmin edilmez.
public enum Genre: String, Codable, CaseIterable, Sendable {
    case horror = "Korku"
    case thriller = "Gerilim"
    case action = "Aksiyon"
    case comedy = "Komedi"
    case drama = "Dram"
    case romance = "Romantik"
    case family = "Aile"
    case animation = "Animasyon"
    case adventure = "Macera"
    case scienceFiction = "Bilim Kurgu"
    case fantasy = "Fantastik"
    case crime = "Suç"
    case mystery = "Gizem"
    case war = "Savaş"
    case western = "Western"
    case history = "Tarih"
    case documentary = "Belgesel"
    case music = "Müzik"

    /// "Tarih" ekranda takvim günü için de geçer, öteki dillerde ikisi ayrı sözcüktür.
    public var shownValue: String {
        self == .history && AppLanguage.current != .turkish ? tr("Tarih filmi") : translated(rawValue)
    }

    /// Aksansız ve küçük harfli kelime başlangıçları. "korku", "korkunc" gibi ekli halleri de yakalar.
    private var stems: [String] {
        switch self {
        case .horror: ["korku", "horror"]
        case .thriller: ["gerilim", "thriller"]
        case .action: ["aksiyon", "action"]
        case .comedy: ["komedi", "comedy", "komodie"]
        case .drama: ["dram"]
        case .romance: ["romantik", "romance", "romantic"]
        case .family: ["aile", "family"]
        case .animation: ["animasyon", "animation", "anime"]
        case .adventure: ["macera", "adventure"]
        case .scienceFiction: ["bilimkurgu", "scifi", "sciencefiction"]
        case .fantasy: ["fantastik", "fantasy", "fantezi"]
        case .crime: ["suc", "crime", "polisiye"]
        case .mystery: ["gizem", "mystery"]
        case .war: ["savas", "war"]
        case .western: ["western"]
        case .history: ["tarih", "history"]
        case .documentary: ["belgesel", "documentary"]
        case .music: ["muzik", "music"]
        }
    }

    /// Kısa kökler başka kelimelerle karışmasın diye tam kelime aranır ("war" ile "warner").
    private static let wholeWords: Set<String> = ["war", "suc"]

    /// "Drama, Sci-Fi & Fantasy" gibi bir metindeki bütün türler.
    public static func all(in text: String) -> [Genre] {
        let key = text.searchKey
            .replacingOccurrences(of: "bilim kurgu", with: "bilimkurgu")
            .replacingOccurrences(of: "bilim-kurgu", with: "bilimkurgu")
            .replacingOccurrences(of: "sci-fi", with: "scifi")
            .replacingOccurrences(of: "science fiction", with: "sciencefiction")
        let words = key.split { !$0.isLetter }.map(String.init)
        return allCases.filter { genre in
            genre.stems.contains { stem in
                words.contains { wholeWords.contains(stem) ? $0 == stem : $0.hasPrefix(stem) }
            }
        }
    }
}
