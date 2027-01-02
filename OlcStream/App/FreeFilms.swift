import Foundation
import StreamCore

/// Hak sahibinin kendi resmi YouTube kanalında ücretsiz yayınladığı tam film.
struct FreeFilm: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    let minutes: Int
    /// Kanalın filme verdiği türler. Tür verilmemişse "Diğer".
    let genres: [String]
    let owner: String

    var video: WebVideo { WebVideo(id: id, name: title) }
    /// Büyük kartlar için yüksek çözünürlüklü görsel.
    var backdrop: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")! }
    var poster: URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
}

enum FreeFilms {
    struct Group: Identifiable, Hashable {
        var id: String { genre }
        let genre: String
        let films: [FreeFilm]

        var list: WebVideoList { WebVideoList(title: translated(genre), videos: films.map(\.video)) }
    }

    /// Liste 28 Aralık 2026'da doğrulanmış resmi kanallardan çıkarıldı. Her filmin kanalı `owner` alanındadır.
    static let groups: [Group] = {
        guard let file = Bundle.main.url(forResource: "ucretsiz-filmler", withExtension: "json"),
            let data = try? Data(contentsOf: file),
            let films = try? JSONDecoder().decode([FreeFilm].self, from: data)
        else {
            assertionFailure("ucretsiz-filmler.json okunamadı")
            return []
        }
        let order = [
            "Korku", "Gerilim", "Komedi", "Dram", "Romantik", "Aile", "Aksiyon", "Yeşilçam", "Yabancı (Türkçe dublaj)",
            "TV filmleri", "İngilizce filmler", "Diğer",
        ]
        return order.map { genre in
            Group(genre: genre, films: films.filter { $0.genres.contains(genre) })
        }
    }()

    /// En üstte gösterilenler: her türden bir film, her gün başkası.
    static func featured(on date: Date = .now) -> [FreeFilm] {
        let day = Int(date.timeIntervalSince1970 / 86_400)
        var shown = Set<String>()
        return groups.compactMap { group in
            let films = group.films.filter { !shown.contains($0.id) }
            guard !films.isEmpty else { return nil }
            let film = films[day % films.count]
            shown.insert(film.id)
            return film
        }
    }
}
