import Foundation

/// Oyuncu adını taşıyan kanallar için Vikipedi'deki portreler. Anahtar istemez.
public struct ActorPhotos: Sendable {
    /// Vikipedi bir istekte en çok elli ad kabul eder.
    static let batchSize = 50
    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// Kategori adı oyuncu kanallarını mı anlatıyor ("M+ | Oyuncular")?
    public static func isActorCategory(_ name: String) -> Bool {
        let name = name.lowercased(with: Locale(identifier: "tr_TR"))
        return ["oyuncular", "aktörler", "sanatçılar", "actors"].contains { name.contains($0) }
    }

    /// Önce Türkçe, bulunamayanlar için İngilizce Vikipedi'ye bakar. Sonuç verilen adlarla anahtarlanır.
    public func photos(for names: [String]) async throws -> [String: URL] {
        var found: [String: URL] = [:]
        for language in ["tr", "en"] {
            let missing = names.filter { found[$0] == nil }
            for start in stride(from: 0, to: missing.count, by: Self.batchSize) {
                let batch = Array(missing[start..<min(start + Self.batchSize, missing.count)])
                found.merge(try await photos(for: batch, language: language)) { first, _ in first }
            }
        }
        return found
    }

    private func photos(for names: [String], language: String) async throws -> [String: URL] {
        var components = URLComponents(string: "https://\(language).wikipedia.org/w/api.php")
        components?.queryItems = [
            "action": "query", "prop": "pageimages|description", "piprop": "thumbnail", "pithumbsize": "250",
            "pilimit": "50", "redirects": "1", "format": "json", "formatversion": "2",
            "titles": names.map(Self.title).joined(separator: "|"),
        ].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url else { return [:] }
        let data = try await http.data(for: HTTPRequest(url: url, headers: ["User-Agent": "OlcStream (iOS)"]))
        guard let query = try JSONDecoder().decode(Answer.self, from: data).query else { return [:] }

        let moves = Dictionary(
            ((query.normalized ?? []) + (query.redirects ?? [])).map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a })
        let pages = Dictionary((query.pages ?? []).map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
        var found: [String: URL] = [:]
        for name in names {
            var title = Self.title(name)
            // Önce yazım düzeltilir, sonra yönlendirme izlenir.
            for _ in 0..<3 { title = moves[title] ?? title }
            if let page = pages[title], page.isPerformer { found[name] = page.thumbnail?.source }
        }
        return found
    }

    /// "HALUK BİLGİNER HD" gibi adları Vikipedi başlığına çevirir.
    static func title(_ name: String) -> String {
        // "JACKIE CHAN" Türkçe kurala göre küçültülürse "Jackıe" olur.
        let isTurkish = name.contains { "ÇĞİÖŞÜ".contains($0) }
        let locale = Locale(identifier: isTurkish ? "tr_TR" : "en_US")
        let words = name.replacingOccurrences(of: "|", with: " ").split(separator: " ")
            .filter { !["HD", "FHD", "UHD", "4K", "SD", "HEVC", "TR"].contains($0.uppercased()) }
        guard words.joined().allSatisfy({ !$0.isLowercase }) else { return words.joined(separator: " ") }
        return words.map { $0.prefix(1) + $0.dropFirst().lowercased(with: locale) }.joined(separator: " ")
    }

    private struct Answer: Decodable {
        struct Move: Decodable {
            let from: String
            let to: String
        }
        struct Page: Decodable {
            struct Image: Decodable { let source: URL }
            let title: String
            let description: String?
            let thumbnail: Image?

            /// Aynı adlı şehir, film veya kanal gösterilmez.
            var isPerformer: Bool {
                guard let description = description?.lowercased() else { return false }
                return ["oyuncu", "aktör", "aktris", "sanatçı", "komedyen", "yönetmen", "actor", "actress", "comedian", "filmmaker"]
                    .contains { description.contains($0) }
            }
        }
        struct Query: Decodable {
            let normalized: [Move]?
            let redirects: [Move]?
            let pages: [Page]?
        }
        let query: Query?
    }
}
