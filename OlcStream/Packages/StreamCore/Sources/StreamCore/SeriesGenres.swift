import Foundation

/// Hesapların dizilerde bildirmediği türler. Sağlayıcılar türü TMDB'den alır, orada diziler için korku,
/// gerilim, romantik ve tarih yoktur. Bu türlerdeki dizilerin adları açık katalogdan (Cinemeta) gelir.
public struct SeriesGenres: Codable, Equatable, Sendable {
    public static let missing: [Genre] = [.horror, .thriller, .romance, .history]
    private static let pageLimit = 8

    private struct Entry: Codable, Equatable {
        let genre: Genre
        let year: Int?
    }

    private var entries: [String: [Entry]] = [:]

    public init() {}

    init(_ titles: [Genre: [TitleInfo]]) {
        for genre in Self.missing {
            for title in titles[genre] ?? [] where !title.name.titleKey.isEmpty {
                entries[title.name.titleKey, default: []].append(Entry(genre: genre, year: title.year))
            }
        }
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// Bir liste bile alınamazsa hata verir, eksik bilgi saklanmaz.
    public static func load(http: any HTTPFetching) async throws -> SeriesGenres {
        let guide = TitleGuide(http: http)
        let titles = try await withThrowingTaskGroup(of: (Genre, [TitleInfo]).self) { group in
            for genre in missing {
                group.addTask {
                    var found: [TitleInfo] = []
                    for page in 0..<pageLimit {
                        guard let next = try await guide.titles(.genre(genre), .series, page: page), !next.isEmpty else { break }
                        found += next
                    }
                    return (genre, found)
                }
            }
            var all: [Genre: [TitleInfo]] = [:]
            for try await (genre, found) in group { all[genre] = found }
            return all
        }
        return SeriesGenres(titles)
    }

    /// `name` sağlayıcının yazdığı gibi verilir. Yıl iki tarafta da varsa tutmalıdır.
    func genres(of name: String) -> [Genre] {
        guard !entries.isEmpty else { return [] }
        let title = ProviderTitle(name)
        return (entries[title.name.titleKey] ?? []).filter { entry in
            guard let year = title.year, let own = entry.year else { return true }
            return abs(year - own) <= 1
        }
        .map(\.genre)
    }
}
