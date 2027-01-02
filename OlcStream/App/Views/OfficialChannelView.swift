import StreamCore
import SwiftUI

/// Yapımcının veya televizyonun doğrulanmış YouTube kanalı. Videoları uygulamanın içinde oynar.
struct OfficialChannel: Identifiable, Hashable, Decodable {
    var id: String { channel }
    let name: String
    /// "UC" ile başlayan YouTube kanal kimliği.
    let channel: String
    /// Ücretsiz filmlerdeki `owner` adı. Kanalın filmi yoksa boştur.
    let owner: String?
    /// Kanalın kendi oynatma listeleri. 28 Aralık 2026'da alındı.
    let lists: [WebVideoList]

    static let all: [OfficialChannel] = {
        guard let file = Bundle.main.url(forResource: "resmi-kanallar", withExtension: "json"),
            let data = try? Data(contentsOf: file),
            let channels = try? JSONDecoder().decode([OfficialChannel].self, from: data)
        else {
            assertionFailure("resmi-kanallar.json okunamadı")
            return []
        }
        return channels
    }()

    /// Aynı film birden fazla türde bulunabildiği için bir kez alınır.
    var films: WebVideoList? {
        var known = Set<String>()
        let films = FreeFilms.groups.flatMap(\.films).filter { $0.owner == owner && known.insert($0.id).inserted }
        return films.isEmpty ? nil : WebVideoList(title: tr("Filmler"), videos: films.map(\.video))
    }
}

/// Kanalın uygulama içindeki sayfası: yeni videolar, tam filmler ve oynatma listeleri.
struct OfficialChannelView: View {
    let channel: OfficialChannel
    @State private var recent: WebVideoList?
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if films != nil || recent != nil || !channel.lists.isEmpty {
                    RowGroup(title: tr("Videolar")) {
                        if let films { VideoListRow(list: films) }
                        if let recent { VideoListRow(list: recent) }
                        ForEach(channel.lists) { VideoListRow(list: $0) }
                    }
                }
                if recent != nil {
                    EmptyView()
                } else if isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if films == nil, channel.lists.isEmpty {
                    ContentUnavailableView(
                        tr("Videolar alınamadı"), systemImage: "wifi.slash",
                        description: Text(tr("İnternet bağlantını kontrol edip yeniden dene.")))
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private var films: WebVideoList? { channel.films }

    private func load() async {
        let found = try? await FilmFeed(http: URLSessionFetcher()).videos(ofChannel: channel.channel)
        if let found, !found.isEmpty {
            recent = WebVideoList(title: tr("Yeni videolar"), videos: found.map { WebVideo(id: $0.id, name: $0.title) })
        }
        isLoading = false
    }
}
