import Foundation

/// Eklentilere özgü sorunlar.
public enum AddonError: Error, Equatable, Sendable {
    case notAnAddon
    /// Eklentinin adresi, kendi ayar sayfasında tamamlanmadan çalışmaz.
    case needsConfiguration
    /// Eklentide gösterilecek bir liste yok.
    case noCatalog
    /// Eklenti yalnızca liste veriyor ve içerik kullanıcının hesaplarında bulunmuyor.
    case notInAccounts
    case noStream
    case torrentOnly
    /// Yayın yalnızca YouTube'da veya kendi sayfasında izlenebilir.
    case onlyOnPage(URL)
}

/// Aynı içerik için seçilebilen bir yayın.
public struct StreamChoice: Hashable, Sendable {
    /// Eklentinin yazdığı açıklama, örneğin kalite. Tek yayınlı kaynaklarda boştur.
    public let name: String
    public let url: URL

    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }
}

/// Eklentinin kendisi hakkında bildirdikleri.
public struct AddonDetails: Hashable, Sendable {
    public let version: String?
    public let text: String?
    public let logo: URL?
    /// Uygulamanın gösterebildiği liste sayısı.
    public let catalogCount: Int
    public let hasStreams: Bool
}

/// Stremio eklenti protokolünü konuşan bir eklenti: `manifest.json` ve ondan türeyen adresler.
/// Eklenti telefona kod yüklemez, yalnızca içerik listesi ve yayın adresi verir.
public struct AddonClient: Sendable {
    /// Bir listeden en fazla bu kadar sayfa okunur. Bazı eklentilerin listesi sonsuza kadar sürer.
    static let maximumPages = 5

    public let name: String
    private let manifest: AddonManifest
    private let base: String
    private let http: any HTTPFetching

    /// `stremio://` adreslerini ve sonunda `manifest.json` olmayan adresleri de kabul eder.
    public static func manifestURL(from address: String) -> URL? {
        var address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.lowercased().hasPrefix("stremio://") {
            address = "https://" + address.dropFirst("stremio://".count)
        } else if !address.contains("://") {
            address = "https://" + address
        }
        guard let url = URL(webAddress: address),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        parts.query = nil
        parts.fragment = nil
        var path = parts.percentEncodedPath
        if !path.hasSuffix("/manifest.json") {
            path += path.hasSuffix("/") ? "manifest.json" : "/manifest.json"
        }
        parts.percentEncodedPath = path
        return parts.url
    }

    public static func connect(_ manifestURL: URL, http: any HTTPFetching) async throws -> AddonClient {
        let data = try await http.data(from: manifestURL)
        guard let manifest = try? JSONDecoder().decode(AddonManifest.self, from: data) else {
            throw AddonError.notAnAddon
        }
        if manifest.needsConfiguration { throw AddonError.needsConfiguration }
        let client = AddonClient(
            name: manifest.name, manifest: manifest,
            base: String(manifestURL.absoluteString.dropLast("manifest.json".count)), http: http)
        guard MediaKind.allCases.contains(where: { !client.catalogs(for: $0).isEmpty }) else {
            throw AddonError.noCatalog
        }
        return client
    }

    /// Yalnızca liste veren eklentilerde `false`: içerik kullanıcının kendi hesaplarından oynatılır.
    public var hasStreams: Bool { manifest.resources.contains { $0.name == "stream" } }

    public var details: AddonDetails {
        AddonDetails(
            version: manifest.version, text: manifest.text, logo: manifest.logo,
            catalogCount: MediaKind.allCases.map { catalogs(for: $0).count }.reduce(0, +), hasStreams: hasStreams)
    }

    // MARK: - İçerik

    /// Eklentinin her listesi bir kategori olur. Yanıt vermeyen liste diğerlerini engellemez.
    public func catalog(for kind: MediaKind) async throws -> Catalog {
        let catalogs = catalogs(for: kind)
        let results = await withTaskGroup(of: (Int, Result<[MediaItem], any Error>).self) { group in
            for (index, catalog) in catalogs.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await items(in: catalog, kind: kind)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var results: [Int: Result<[MediaItem], any Error>] = [:]
            for await (index, result) in group { results[index] = result }
            return catalogs.indices.compactMap { results[$0] }
        }
        let loaded = results.compactMap { try? $0.get() }
        if loaded.isEmpty, let first = results.first { _ = try first.get() }
        let media = loaded.flatMap { $0 }
        // Karışık listede bu türden içerik olmayabilir, boş kategori gösterilmez.
        let filled = Set(media.map(\.categoryID))
        return Catalog(
            categories: catalogs.filter { !$0.isMixed || filled.contains($0.categoryID) }
                .map { MediaCategory(id: $0.categoryID, name: $0.title ?? name) },
            items: media)
    }

    private func catalogs(for kind: MediaKind) -> [AddonManifest.Catalog] {
        manifest.catalogs.filter {
            $0.requiredExtras.isEmpty && ($0.type == kind.addonType || $0.isMixed && kind != .live)
        }
    }

    private func items(in catalog: AddonManifest.Catalog, kind: MediaKind) async throws -> [MediaItem] {
        var items: [MediaItem] = []
        var known = Set<String>()
        for page in 0..<Self.maximumPages {
            let metas: [AddonMeta]
            do {
                let extras = [
                    catalog.defaultGenre.map { "genre=\($0.percentEncoded)" }, page == 0 ? nil : "skip=\(known.count)",
                ].compactMap { $0 }
                let extra = extras.isEmpty ? nil : extras.joined(separator: "&")
                let answer: AddonMetas = try await fetch("catalog", catalog.type, catalog.id, extra: extra)
                metas = answer.metas
            } catch where page > 0 {
                break
            }
            let fresh = metas.filter { known.insert($0.id).inserted }
            items += fresh.filter { !catalog.isMixed || $0.type == kind.addonType }.map { meta in
                MediaItem(
                    // Aynı film eklentinin birden fazla listesinde bulunabilir.
                    id: "\(kind.rawValue)-\(catalog.categoryID)/\(meta.id)",
                    kind: kind,
                    name: meta.name,
                    artworkURL: meta.poster,
                    categoryID: catalog.categoryID,
                    genres: Genre.all(in: meta.genres.joined(separator: ", ")),
                    addonID: meta.id
                )
            }
            if fresh.isEmpty || !catalog.supportsPaging { break }
        }
        return items
    }

    /// İçeriği başka hesaplarda aramaya yetecek bilgi. Kimlik biliniyorsa IMDb'ninkidir.
    public func title(kind: MediaKind, id: String) async throws -> TitleInfo {
        let meta = try await meta(kind, id: id)
        return TitleInfo(
            id: meta.imdbID ?? id, kind: kind, name: meta.name, year: meta.year.flatMap { Int($0.prefix(4)) },
            posterURL: meta.poster, backgroundURL: nil, logoURL: nil, rating: nil, plot: meta.plot, genres: [],
            cast: meta.cast, runtime: meta.runtime, tmdbID: nil, trailerID: nil)
    }

    public func movieDetails(id: String) async throws -> MovieDetails {
        let meta = try await meta(.movie, id: id)
        return MovieDetails(
            plot: meta.plot, genre: meta.genreText, releaseDate: meta.year, duration: meta.runtime,
            cast: meta.cast.isEmpty ? nil : meta.cast.joined(separator: ", "))
    }

    public func seriesDetails(id: String) async throws -> SeriesDetails {
        let meta = try await meta(.series, id: id)
        let bySeason = Dictionary(grouping: meta.videos.enumerated()) { $0.element.season ?? 1 }
        // Özel bölümler (0. sezon) en sonda durur.
        let numbers = bySeason.keys.sorted { ($0 == 0 ? Int.max : $0) < ($1 == 0 ? Int.max : $1) }
        let seasons = numbers.map { number in
            let videos = bySeason[number, default: []].enumerated().map { position, video in
                Episode(
                    id: video.offset, number: video.element.episode ?? position + 1,
                    title: video.element.title ?? tr("\(video.element.episode ?? position + 1). bölüm"),
                    fileExtension: "", duration: video.element.runtime, addonID: video.element.id, season: number)
            }
            return Season(number: number, episodes: videos.sorted { $0.number < $1.number })
        }
        return SeriesDetails(
            plot: meta.plot, genre: meta.genreText, seasons: seasons,
            cast: meta.cast.isEmpty ? nil : meta.cast.joined(separator: ", "))
    }

    private func meta(_ kind: MediaKind, id: String) async throws -> AddonMeta {
        struct Answer: Decodable { let meta: AddonMeta }
        let answer: Answer = try await fetch("meta", kind.addonType, id)
        return answer.meta
    }

    // MARK: - Oynatma

    /// Eklentinin sırası korunur, yalnızca iPhone'un kendi oynatıcısının açabildikleri öne geçer. En az bir yayın döner.
    public func streams(kind: MediaKind, id: String) async throws -> [StreamChoice] {
        struct Answer: Decodable {
            let streams: LossyList<AddonStream>
        }
        let answer: Answer = try await fetch("stream", kind.addonType, id)
        let streams = answer.streams.elements
        let direct = streams.filter { !$0.needsHeaders }.enumerated().compactMap { position, stream in
            stream.url.map { StreamChoice(name: stream.label ?? tr("Yayın \(position + 1)"), url: $0) }
        }
        if !direct.isEmpty {
            return direct.filter { !PlaybackSupport.needsEmbeddedPlayer($0.url) }
                + direct.filter { PlaybackSupport.needsEmbeddedPlayer($0.url) }
        }
        if let page = streams.lazy.compactMap(\.page).first { throw AddonError.onlyOnPage(page) }
        throw streams.contains(where: \.isTorrent) ? AddonError.torrentOnly : AddonError.noStream
    }

    private func fetch<Response: Decodable>(
        _ resource: String, _ type: String, _ id: String, extra: String? = nil
    ) async throws -> Response {
        let path = [resource, type.percentEncoded, id.percentEncoded, extra].compactMap { $0 }.joined(separator: "/")
        guard let url = URL(webAddress: "\(base)\(path).json") else { throw SourceError.invalidAddress }
        let data = try await http.data(from: url)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw AddonError.notAnAddon
        }
    }
}

extension MediaKind {
    fileprivate var addonType: String {
        switch self {
        case .live: "tv"
        case .movie: "movie"
        case .series: "series"
        }
    }
}

// MARK: - Eklenti yanıtları

private struct AddonManifest: Decodable, Sendable {
    struct Resource: Decodable, Sendable {
        let name: String

        private enum CodingKeys: String, CodingKey { case name }

        /// `"stream"` veya `{"name": "stream", …}`.
        init(from decoder: any Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.name = name
            } else {
                name = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .name)
            }
        }
    }

    struct Catalog: Decodable, Sendable {
        private struct Extra: Decodable {
            let name: String
            let isRequired: Bool?
            let options: [String]?
        }

        private static let standardTypes: Set<String> = ["movie", "series", "tv", "channel", "events"]

        let type: String
        let id: String
        let name: String?
        let supportsPaging: Bool
        /// Arama metni gibi, verilmeden listenin açılmadığı bilgiler.
        let requiredExtras: [String]
        /// Tür seçmeden açılmayan listede ilk seçenek ("Tümü").
        let defaultGenre: String?

        /// "Türkçe" gibi eklentinin kendi bölümü: içinde hem film hem dizi olabilir.
        /// YouTube bölümleri dışarıda kalır, onların videosunu açacak adres listede bulunmaz.
        var isMixed: Bool { !Self.standardTypes.contains(type) && !type.lowercased().contains("youtube") }
        var categoryID: String { isMixed ? "\(type)/\(id)" : id }
        var title: String? { isMixed && name != type ? [type, name].compactMap { $0 }.joined(separator: ": ") : name }

        private enum CodingKeys: String, CodingKey { case type, id, name, extra, extraSupported, extraRequired }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            type = try values.decode(String.self, forKey: .type)
            id = try values.decode(String.self, forKey: .id)
            name = values.text(.name)
            let extras = values.list(.extra, of: Extra.self)
            supportsPaging = (extras.map(\.name) + values.list(.extraSupported, of: String.self)).contains("skip")
            let required = extras.filter { $0.isRequired == true }.map(\.name) + values.list(.extraRequired, of: String.self)
            defaultGenre = required.contains("genre") ? extras.first { $0.name == "genre" }?.options?.first : nil
            let hasDefault = defaultGenre != nil
            requiredExtras = required.filter { $0 != "genre" || !hasDefault }
        }
    }

    let name: String
    let resources: [Resource]
    let catalogs: [Catalog]
    let needsConfiguration: Bool
    let version: String?
    let text: String?
    let logo: URL?

    private struct Hints: Decodable { let configurationRequired: Bool? }
    private enum CodingKeys: String, CodingKey { case id, name, version, description, logo, resources, catalogs, behaviorHints }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        _ = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        resources = values.list(.resources, of: Resource.self)
        catalogs = values.list(.catalogs, of: Catalog.self)
        needsConfiguration = (try? values.decode(Hints.self, forKey: .behaviorHints))?.configurationRequired ?? false
        version = values.text(.version)
        text = values.text(.description)
        logo = values.webURL(.logo)
    }
}

private struct AddonMetas: Decodable {
    let metas: [AddonMeta]

    private enum CodingKeys: String, CodingKey { case metas }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard values.contains(.metas) else { throw AddonError.notAnAddon }
        metas = values.list(.metas, of: AddonMeta.self)
    }
}

private struct AddonMeta: Decodable {
    struct Video: Decodable {
        let id: String
        let title: String?
        let season: Int?
        let episode: Int?
        let runtime: String?

        private enum CodingKeys: String, CodingKey { case id, title, name, season, episode, number, runtime }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            title = values.text(.title) ?? values.text(.name)
            season = values.integer(.season)
            episode = values.integer(.episode) ?? values.integer(.number)
            runtime = values.text(.runtime)
        }
    }

    let id: String
    let type: String?
    let imdbID: String?
    let name: String
    let poster: URL?
    let genres: [String]
    let plot: String?
    let year: String?
    let runtime: String?
    let cast: [String]
    let videos: [Video]

    var genreText: String? { genres.isEmpty ? nil : genres.joined(separator: ", ") }

    private enum CodingKeys: String, CodingKey {
        case id, type, name, poster, genres, genre, description, releaseInfo, runtime, cast, videos
        case imdbID = "imdb_id"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        type = values.text(.type)
        imdbID = values.text(.imdbID).flatMap { $0.hasPrefix("tt") ? $0 : nil }
        poster = values.webURL(.poster)
        let genres = values.list(.genres, of: String.self)
        self.genres = genres.isEmpty ? values.list(.genre, of: String.self) : genres
        plot = values.text(.description)
        year = values.text(.releaseInfo)
        runtime = values.text(.runtime)
        cast = values.list(.cast, of: String.self)
        videos = values.list(.videos, of: Video.self)
    }
}

private struct AddonStream: Decodable {
    let label: String?
    let url: URL?
    let page: URL?
    let isTorrent: Bool
    /// iPhone'un oynatıcısına özel başlık verilemediği için böyle yayınlar açılmaz.
    let needsHeaders: Bool

    private struct Hints: Decodable {
        struct Headers: Decodable { let request: [String: String]? }
        let proxyHeaders: Headers?
    }

    private enum CodingKeys: String, CodingKey { case url, ytId, externalUrl, infoHash, behaviorHints, name, title, description }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        url = values.webURL(.url)
        let parts = [values.text(.name), values.text(.description) ?? values.text(.title)].compactMap { $0 }
        label = parts.isEmpty ? nil : parts.joined(separator: " · ").replacingOccurrences(of: "\n", with: " ")
        let youTube = values.text(.ytId).flatMap { URL(string: "https://www.youtube.com/watch?v=\($0.percentEncoded)") }
        page = youTube ?? values.webURL(.externalUrl)
        isTorrent = values.contains(.infoHash)
        let headers = (try? values.decode(Hints.self, forKey: .behaviorHints))?.proxyHeaders?.request
        needsHeaders = headers?.isEmpty == false
    }
}
