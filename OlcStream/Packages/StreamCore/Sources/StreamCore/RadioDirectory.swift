import Foundation

public struct RadioStation: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public internal(set) var logo: URL?
    /// İki harfli ülke kodu.
    public let country: String
    /// Virgülle ayrılmış tür etiketleri. Eski favorilerde yoktur.
    public var tags: String?

    public init(id: String, name: String, url: URL, logo: URL?, country: String, tags: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.logo = logo
        self.country = country
        self.tags = tags
    }
}

extension RadioStation {
    private static let commonWords: Set<String> = ["fm", "radyo", "radio", "turkiye", "turkey", "tr", "canli", "live"]

    /// Ülkesi ve adının ayırt edici kısmı. Geriye anlamlı bir ad kalmıyorsa `nil`.
    fileprivate var logoKey: String? {
        let words = name.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let own = words.filter { !Self.commonWords.contains($0) }.joined(separator: " ")
        return own.count < 3 ? nil : "\(country) \(own)"
    }
}

public struct RadioCountry: Hashable, Identifiable, Sendable {
    public var id: String { code }
    public let code: String
    public let stationCount: Int
}

/// Radio Browser'ın herkese açık, anahtar istemeyen radyo listesi.
public struct RadioDirectory: Sendable {
    /// Gönüllülerin yürüttüğü sunucular. Yanıt vermeyen olursa sıradaki denenir.
    private static let servers = ["de1", "de2", "all"]
    /// iPhone'un oynatıcısı bu biçimleri açamaz.
    private static let unsupportedCodecs = ["OGG", "FLAC", "OPUS"]

    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// En çok dinlenen başta. Aynı adlı radyolardan yalnızca en çok dinleneni kalır.
    public func stations(in country: String) async throws -> [RadioStation] {
        Self.playable(try await search("countrycode=\(country.percentEncoded)", limit: 2000))
    }

    /// Adında arananı içeren radyolar, bütün ülkelerden.
    public func stations(named name: String) async throws -> [RadioStation] {
        Self.playable(try await search("name=\(name.percentEncoded)", limit: 100))
    }

    /// Dünyada en çok dinlenenler. Büyük ülkeler listeyi doldurmasın diye her ülkeden en çok `perCountry` radyo alınır.
    public func worldwide(perCountry: Int) async throws -> [RadioStation] {
        var counts: [String: Int] = [:]
        return Self.playable(try await search("is_https=true", limit: 1000)).filter { station in
            counts[station.country, default: 0] += 1
            return counts[station.country, default: 0] <= perCountry
        }
    }

    /// Dünyanın her yerinden rastgele radyolar. Listenin tamamı on binlerce kayıt olduğundan her istekte başka bir bölümü gelir.
    public func anywhere() async throws -> [RadioStation] {
        Self.playable(try await search("", limit: 1000, order: "random"))
    }

    /// Bütün ülkelerden bir türün radyoları tek listede: önce Türkiye'dekiler, her bölümde en çok dinlenen başta.
    public func stations(of genre: RadioGenre) async throws -> [RadioStation] {
        // Dünya sıralamasında geride kalan Türk radyoları da listeye girsin.
        var answers = try await search("countrycode=TR", limit: 2000)
        for tag in genre.searchTags {
            answers += try await search("tag=\(tag.percentEncoded)", limit: 400)
        }
        for name in genre.searchNames {
            answers += try await search("name=\(name.percentEncoded)", limit: 100)
        }
        let sorted = answers.sorted {
            let (first, second) = ($0.station.country == "TR", $1.station.country == "TR")
            return first == second ? $0.clicks > $1.clicks : first
        }
        return genre.unmixed(Self.playable(sorted).filter { $0.genres.contains(genre) })
    }

    private func search(_ filter: String, limit: Int, order: String = "clickcount") async throws -> [Station] {
        let answers: LossyList<Station> = try await fetch(
            "stations/search?\(filter)&hidebroken=true&order=\(order)&reverse=true&limit=\(limit)")
        return answers.elements
    }

    private static func playable(_ answers: [Station]) -> [RadioStation] {
        // Aynı radyonun listedeki başka bir kaydında logo olabilir: "VİRGİN RADYO" ile "Virgin Radio Türkiye".
        var logos: [String: URL] = [:]
        for station in answers.map(\.station) {
            if let logo = station.logo, let key = station.logoKey, logos[key] == nil { logos[key] = logo }
        }
        var known = Set<String>()
        return answers.compactMap { answer in
            guard !unsupportedCodecs.contains(where: answer.codec.contains),
                known.insert(answer.station.name.searchKey).inserted
            else { return nil }
            var station = answer.station
            if station.logo == nil, let key = station.logoKey { station.logo = logos[key] }
            return station
        }
    }

    /// Radyosu en çok olan ülke başta.
    public func countries() async throws -> [RadioCountry] {
        let answers: LossyList<Country> = try await fetch("countries?hidebroken=true")
        return answers.elements.map(\.country).sorted { $0.stationCount > $1.stationCount }
    }

    /// Radio Browser sıralamayı dinlenme sayısından yapar ve uygulamalardan bunu bildirmelerini ister.
    public func reportListening(to station: RadioStation) async {
        let _: LossyList<Country>? = try? await fetch("url/\(station.id.percentEncoded)")
    }

    private func fetch<Response: Decodable>(_ path: String) async throws -> Response {
        var failure: any Error = SourceError.unreachable
        for server in Self.servers {
            guard let url = URL(string: "https://\(server).api.radio-browser.info/json/\(path)") else { break }
            do {
                // Sunucular uygulamaların kendini tanıtmasını ister.
                let data = try await http.data(for: HTTPRequest(url: url, headers: ["User-Agent": "OlcStream"]))
                return try JSONDecoder().decode(Response.self, from: data)
            } catch {
                if error is CancellationError { throw error }
                failure = error is SourceError ? error : SourceError.unexpectedResponse
            }
        }
        throw failure
    }

    private struct Station: Decodable {
        let station: RadioStation
        let codec: String
        let clicks: Int

        private enum CodingKeys: String, CodingKey {
            case stationuuid, name, url, favicon, countrycode, codec, tags, clickcount
            case resolved = "url_resolved"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = values.text(.stationuuid), let name = values.text(.name),
                let url = values.webURL(.resolved) ?? values.webURL(.url)
            else { throw SourceError.unexpectedResponse }
            station = RadioStation(
                id: id, name: name, url: url, logo: values.webURL(.favicon), country: values.text(.countrycode) ?? "",
                tags: values.text(.tags))
            clicks = values.integer(.clickcount) ?? 0
            codec = (values.text(.codec) ?? "").uppercased()
        }
    }

    private struct Country: Decodable {
        let country: RadioCountry

        private enum CodingKeys: String, CodingKey {
            case code = "iso_3166_1"
            case count = "stationcount"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let code = values.text(.code), code.count == 2 else { throw SourceError.unexpectedResponse }
            country = RadioCountry(code: code, stationCount: values.integer(.count) ?? 0)
        }
    }
}
