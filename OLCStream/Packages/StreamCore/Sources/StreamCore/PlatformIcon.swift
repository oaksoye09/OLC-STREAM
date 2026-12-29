import Foundation

/// Platformların App Store'daki kendi simgeleri. Uygulamada resim taşınmaz, adresleri Apple'dan sorulur.
extension Platform {
    /// App Store kimliği ve bulunduğu mağaza. BluTV'nin artık uygulaması yok.
    private var app: (id: Int, store: String)? {
        switch self {
        case .netflix: (363_590_051, "tr")
        case .prime: (545_519_333, "tr")
        case .disney: (1_446_075_923, "tr")
        case .hbo: (1_666_653_815, "tr")
        case .apple: (1_174_078_549, "tr")
        case .blutv: nil
        case .exxen: (1_543_402_064, "tr")
        case .gain: (1_516_180_910, "tr")
        case .tod: (1_615_398_541, "tr")
        case .tabii: (1_668_441_657, "tr")
        case .paramount: (530_168_168, "us")
        case .hulu: (376_510_438, "us")
        case .discovery: (1_498_327_873, "us")
        case .mubi: (626_148_774, "tr")
        case .tvplus: (835_880_015, "tr")
        case .puhu: (1_139_761_721, "tr")
        case .bein: (603_336_861, "tr")
        }
    }

    /// Bulunabilen simgelerin adresleri, platformun adına göre.
    public static func icons(http: any HTTPFetching) async -> [String: URL] {
        var found: [String: URL] = [:]
        for store in ["tr", "us"] {
            let apps = Dictionary(
                uniqueKeysWithValues: allCases.compactMap { platform in
                    platform.app.flatMap { $0.store == store ? ($0.id, platform.rawValue) : nil }
                })
            let ids = apps.keys.sorted().map(String.init).joined(separator: ",")
            guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(ids)&country=\(store)"),
                let data = try? await http.data(for: HTTPRequest(url: url)),
                let answer = try? JSONDecoder().decode(Answer.self, from: data)
            else { continue }
            for result in answer.results {
                if let name = apps[result.trackId], let icon = result.artworkUrl512 { found[name] = icon }
            }
        }
        return found
    }

    private struct Answer: Decodable {
        struct Result: Decodable {
            let trackId: Int
            let artworkUrl512: URL?
        }
        let results: [Result]
    }
}
