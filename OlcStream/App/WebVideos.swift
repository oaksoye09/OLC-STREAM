import Foundation
import StreamCore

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

    static let turkey = cameras.first { $0.title == "Kameralar: Türkiye" }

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
}

/// Bir ilin kameraları: belediyenin kendi adresinden oynayanlar ve sahibinin YouTube yayınları.
struct CameraProvince: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let direct: [TrafficCamera]
    let videos: [WebVideo]

    var count: Int { direct.count + videos.count }
    /// Adlarda il yinelenmez.
    var list: WebVideoList {
        WebVideoList(title: name, videos: videos.map { WebVideo(id: $0.id, name: String($0.name.dropFirst(name.count + 2)), channel: $0.channel) })
    }

    /// Adı "İl: Yer" olan kameralar il il, alfabetik.
    static let all: [CameraProvince] = {
        let videos = Dictionary(grouping: WebVideoList.turkey?.videos ?? []) { String($0.name.prefix { $0 != ":" }) }
        let direct = Dictionary(grouping: CameraRegion.turkishViews, by: \.place)
        return Set(videos.keys).union(direct.keys)
            .map { CameraProvince(name: $0, direct: direct[$0] ?? [], videos: videos[$0] ?? []) }
            .sorted { $0.name.compare($1.name, locale: Locale(identifier: "tr_TR")) == .orderedAscending }
    }()
}

/// Bir listeden izlenecek video. Listedeki diğerlerine oynatıcıdan geçilir.
struct WatchRequest: Hashable {
    let video: WebVideo
    let list: WebVideoList
}
