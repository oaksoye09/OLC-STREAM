import Foundation

/// Listelere son bakıştan sonra eklenenler.
public struct NewContent: Equatable, Sendable {
    /// Beklenen film ve diziler, hesapta bulunan karşılıklarıyla.
    public let arrivals: [Arrival]
    /// Seçilen türlerdeki yeni içerik, yeniden eskiye.
    public let additions: [Addition]
    /// Bir sonraki bakışın başlangıcı.
    public let newestDate: Int

    public struct Arrival: Equatable, Sendable {
        public let title: TitleInfo
        public let item: MediaItem
    }

    public struct Addition: Equatable, Sendable {
        public let genre: Genre
        public let items: [MediaItem]
    }

    /// `lastDate` boşsa ilk bakıştır: eldeki içerik yeni sayılmaz, yalnızca beklenenler aranır.
    public init(in catalog: Catalog, wishes: [TitleInfo], genres: Set<Genre>, after lastDate: Int?) {
        arrivals = wishes.compactMap { wish in
            catalog.items(matching: wish).first.map { Arrival(title: wish, item: $0) }
        }
        newestDate = max(lastDate ?? 0, catalog.newest.first?.addedAt ?? 0)
        guard let lastDate else {
            additions = []
            return
        }
        // Birden fazla türü olan içerik yalnızca ilk türünde sayılır.
        var seen = Set<String>()
        additions = catalog.genres.filter { genres.contains($0.genre) }.compactMap { group in
            let new = group.items.filter { ($0.addedAt ?? 0) > lastDate && seen.insert($0.id).inserted }
                .sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
            return new.isEmpty ? nil : Addition(genre: group.genre, items: new)
        }
    }
}
