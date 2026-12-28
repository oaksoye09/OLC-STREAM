import Foundation

/// Sahibinin YouTube'da herkese açık yayınladığı video veya canlı yayın.
struct WebVideo: Identifiable, Hashable, Decodable {
    let id: String
    let name: String
    /// Canlı yayının adresi değişirse kanalın o anki yayını buradan bulunur.
    /// Kanalın birden fazla canlı yayını varsa yanlışı açmamak için boştur.
    var channel: String?

    var page: URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
    var picture: URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
}

struct WebVideoList: Identifiable, Hashable, Decodable {
    var id: String { title }
    let title: String
    let videos: [WebVideo]
    /// Canlı yayınlar YouTube'un denetimsiz görünümüyle açılır: ileri geri alınmadıkları için düğmeler gerekmez.
    var isLive: Bool { videos.allSatisfy { Self.liveIDs.contains($0.id) } }
    private static let liveIDs = Set(live.flatMap(\.videos).map(\.id))

    /// Kanalların, belediyelerin ve kamera sahiplerinin kendi canlı yayınları.
    /// Yayınlar 28 Aralık 2026'da tek tek kontrol edildi.
    static let live: [WebVideoList] = {
        guard let file = Bundle.main.url(forResource: "ucretsiz-canli", withExtension: "json"),
            let data = try? Data(contentsOf: file),
            let lists = try? JSONDecoder().decode([WebVideoList].self, from: data)
        else {
            assertionFailure("ucretsiz-canli.json okunamadı")
            return []
        }
        return lists
    }()

    static let cameras = live.filter { $0.title.hasPrefix("Kameralar") }

    /// Adı "Ülke: Şehir" olan kameralar ülke ülke, alfabetik.
    static let camerasByCountry: [WebVideoList] = {
        let abroad = cameras.first { $0.title == "Kameralar: diğer ülkeler" }?.videos ?? []
        return Dictionary(grouping: abroad) { camera -> String in
            let country = String(camera.name.prefix { $0 != ":" })
            // "Avusturya turu" Avusturya'nın altında durur, "Dünya turu" kendi başına.
            return country.hasSuffix(" turu") && country != "Dünya turu" ? String(country.dropLast(5)) : country
        }
        .map { WebVideoList(title: $0.key, videos: $0.value) }
        .sorted { $0.title.compare($1.title, locale: Locale(identifier: "tr_TR")) == .orderedAscending }
    }()

    /// Canlı sekmesinde de gösterilen televizyon kanalları.
    static let television = Array(live.prefix(4))
}

/// Bir listeden izlenecek video. Listedeki diğerlerine oynatıcıdan geçilir.
struct WatchRequest: Hashable {
    let video: WebVideo
    let list: WebVideoList
}
