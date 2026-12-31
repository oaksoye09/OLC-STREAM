import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Bir YouTube kanalının herkese açık RSS akışındaki son videolar.
/// Akış süre vermediği için tam filmler başlıktan ayırt edilir.
public struct FilmFeed: Sendable {
    public struct Film: Codable, Hashable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let published: Date
    }

    /// Filmlerini YouTube'da kendileri yayınlayan yapımcıların kanalları.
    public static let producers = [
        "UC2jiEsQcSHmgcEsWpNuRTMA",  // Muhteşem Film
        "UCEz0vUNtEPYyxhM-xKhQ4EQ",  // TAFF Pictures
        "UC1gCkRvxw-9QRkp0jBw0cog",  // HM Productions
        "UCcpY8WNM1xHPb8t2rjjZmwg",  // Avşar Film
        "UCUX_iQoFXw2nYzIuuYdeWhg",  // Erler Film
        "UCz1UfNp9VFp9R1HEFn5PY5A",  // Kurtlar Vadisi
        "UCfIf5PT-O5D6OjWMxGhF0kQ",  // Fanatik Klasik Film
        "UCAJcU9SesgVqsJ8M0l7zYrA",  // Fanatik Film - Yerli
        "UCq2sXHHjY9AYkxN93SWtzMQ",  // Burç Film Arşivi
        "UCYaAScGUBCzuiVeroAK6gSA",  // Boyut Film
        "UCXg94u0KA8tZKsB4pZif1Bw",  // Sugarworkz
        "UCUALYmnkEmx8vlxIbpr2gmw",  // Arzu Film
        "UChpw5ERAQlYT7-BV2F9iqTQ",  // Murat Film
        "UCq48uEfBaDkNkPJj-RpdMSg",  // CiNENET Türkiye
        "UCHumSHRFQ8skiHTY75sxytQ",  // Gülşah Film
        "UCN2-7MQHxM-l0mgi00xsr1Q",  // Özen Film
        "UCLcWLdQpT7b_ckwkr6K7KPQ",  // MRT Film
        "UC569ivuu873r3P6POVH82jQ",  // Enis Özkan Film
        "UCDpnylF7rZxbdKfJSRB28Ag",  // REDMAX TV
        "UCtx8IL0v-JRafUCYqPxOVfw",  // Formuna Film
        "UCZcrFBRznrUBGhfZdZ04-Gw",  // FilmMedya
        "UCJZPVhecrE2L4uwPXnmvb1g",  // Boyoz Akademi
        "UC8FMaFeuV2fxOlDur2eqBUQ",  // W8 Yapım
        "UCNGlHFdWl2Vr9Lulq9WCXbw",  // Cinemoon Film
        "UCgmAA24tjoS-tWifahGa1ew",  // Union Sinema
        "UCzdkMmuz8KDrDLtmD7W571A",  // Network Film
        "UCiaKjJZY8JXNyUKNavXtrLA",  // Weco Film
        "UCPevkZnu1wCLM2y5Kzm10EQ",  // Film Şimdi
    ]

    /// Filmi uygulamada açan bağlantı: "olcstream://izle/p-B7KNcLdQM".
    public static func link(to film: Film) -> URL? {
        URL(string: "olcstream://izle/\(film.id)")
    }

    public static func filmID(in link: URL) -> String? {
        guard link.scheme == "olcstream", link.host() == "izle" else { return nil }
        let id = link.lastPathComponent
        return isVideoID(id) ? id : nil
    }

    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// `channel`, "UC" ile başlayan kanal kimliğidir. Akış kısa videoları (Shorts) içermez.
    public func films(ofChannel channel: String) async throws -> [Film] {
        try await feed(ofChannel: channel, isIncluded: Self.isFullFilm, name: Self.name)
    }

    /// Kanalın film olsun olmasın son videoları, kendi başlıklarıyla.
    public func videos(ofChannel channel: String) async throws -> [Film] {
        try await feed(ofChannel: channel, isIncluded: { _ in true }, name: { $0 })
    }

    private func feed(
        ofChannel channel: String, isIncluded: (String) -> Bool, name: (String) -> String
    ) async throws -> [Film] {
        let address = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULF\(channel.dropFirst(2))"
        guard let url = URL(string: address) else { throw SourceError.invalidAddress }
        return Self.entries(in: try await http.data(from: url), isIncluded: isIncluded, name: name)
    }

    static func films(in data: Data) -> [Film] {
        entries(in: data, isIncluded: isFullFilm, name: name)
    }

    private static func entries(
        in data: Data, isIncluded: (String) -> Bool, name: (String) -> String
    ) -> [Film] {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.entries.compactMap { entry in
            guard isIncluded(entry.title), isVideoID(entry.id),
                let published = try? Date(entry.published, strategy: .iso8601)
            else { return nil }
            return Film(id: entry.id, title: name(entry.title), published: published)
        }
    }

    static func isFullFilm(_ title: String) -> Bool {
        let title = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("ı", with: "i")
        let signs = ["film", "tek parca", "[4k]", "restorasyonlu", "full hd", "turkce dublaj"]
        let clips = [
            "fragman", "bolum", "sahne", "sinema", "replik", "ozel", "kamera arkasi", "maraton", "anlari", "anlatiyor",
            "serisi", "film muzi", "sarki", "klip", "official", "erotik", "ciplak", "+18",
        ]
        return signs.contains(where: title.contains) && !clips.contains(where: title.contains)
    }

    /// "Siccin 9 I Full Film 4K I Türk Korku Filmi" → "Siccin 9"
    static func name(in title: String) -> String {
        var end = title.endIndex
        for separator in [
            " | ", " I ", " (Full", " [4K", " (Restorasyonlu", " (19", " (20", " / ", " Türk Filmi", " - HD ", " Adlı Yerli", " : Türk", " ( Korku",
        ] {
            if let range = title.range(of: separator, options: .caseInsensitive), range.lowerBound < end {
                // Küçük "i" ile ayrılmış sözcükler adın parçasıdır.
                if separator == " I ", title[range] != " I " { continue }
                end = range.lowerBound
            }
        }
        let name = title[..<end].trimmingCharacters(in: CharacterSet(charactersIn: " -–"))
        return name.isEmpty ? title : name
    }

    /// Kimlik oynatıcının sayfasına yazıldığı için yalnızca beklenen harfler kabul edilir.
    private static func isVideoID(_ id: String) -> Bool {
        id.count == 11 && id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
                true
            default: false
            }
        }
    }
}

private final class FeedReader: NSObject, XMLParserDelegate {
    struct Entry {
        var id = ""
        var title = ""
        var published = ""
    }

    private(set) var entries: [Entry] = []
    private var entry: Entry?
    private var text = ""

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
    ) {
        if name == "entry" { entry = Entry() }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "yt:videoId": entry?.id = text
        case "title": entry?.title = text
        case "published": entry?.published = text
        case "entry":
            if let entry { entries.append(entry) }
            entry = nil
        default: break
        }
        text = ""
    }
}
