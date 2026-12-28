import Foundation

/// Internet Archive'daki telifsiz filmler. Archive Watch'ın sitesinde herkese açık verdiği Xtream adresinden okunur.
///
/// Archive Watch'ın listesinde telifi süren filmler de var (28 Aralık 2026'da "The Seventh Seal", "Breathless" ve
/// "Tokyo Story" görüldü), dizileri ise hiç denetlenmemiş. Bu yüzden liste olduğu gibi gösterilmez, `includes` süzer.
public enum PublicDomainCinema {
    public static let name = "Telifsiz sinema"
    public static let website = URL(string: "https://archivewatch.org/")!
    /// Sabit olduğu için yedekten dönünce ikinci kez eklenmez.
    public static let sourceID = UUID(uuidString: "7E1F5128-51E3-4A0C-9C0B-0A7C1B5E1930")!
    /// Kişisel bir hesap değil, sitede yazan ortak giriş.
    public static let account = try! XtreamAccount(
        server: "https://archivewatch-pulse.benwilkoff.workers.dev", username: "archivewatch", password: "archivewatch")

    /// Haber filmi, reklam, kısa film ve televizyon bölümleri alınmaz.
    static let categories = [
        MediaCategory(id: "4", name: "Telifsiz klasik filmler"),
        MediaCategory(id: "7", name: "Sessiz filmler"),
        MediaCategory(id: "1", name: "Eski çizgi filmler"),
    ]

    public static func catalog(http: any HTTPFetching, now: Date = .now) async throws -> Catalog {
        let lists = try await withThrowingTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, category) in categories.enumerated() {
                group.addTask { (index, try await films(in: category, http: http, now: now)) }
            }
            var lists = [[MediaItem]](repeating: [], count: categories.count)
            for try await (index, films) in group { lists[index] = films }
            return lists
        }
        return Catalog(categories: categories, items: lists.flatMap { $0 })
    }

    private static func films(in category: MediaCategory, http: any HTTPFetching, now: Date) async throws -> [MediaItem] {
        let url = account.apiURL(action: "get_vod_streams", parameters: [("category_id", category.id)])
        let data = try await http.data(from: url)
        guard let records = try? JSONDecoder().decode([Attempt].self, from: data) else {
            throw SourceError.unexpectedResponse
        }
        return records.compactMap(\.film).filter { includes($0, now: now) }.map { film in
            MediaItem(
                id: "\(MediaKind.movie.rawValue)-\(film.id)", kind: .movie, name: film.name, artworkURL: film.artwork,
                categoryID: category.id, remoteID: film.id, fileExtension: film.fileExtension,
                // Binlerce sessiz ve kısa film, hesapların tür listelerini doldurmasın diye yalnızca kendi kategorisinde durur.
                genres: category.id == "4" ? film.genre.map(Genre.all(in:)) ?? [] : [])
        }
    }

    /// ABD'de bir film, yayımlandığı yılın sonundan 95 yıl sonra telifsiz olur.
    /// TMDB kaydı olmayanlarda yıl çoğu zaman yanlıştır, onlar alınmaz.
    static func includes(_ film: Film, now: Date) -> Bool {
        if knownFree.contains(film.id) { return true }
        guard film.hasTMDBRecord, let year = film.year, year > 1880 else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return year + 95 < calendar.component(.year, from: now)
    }

    /// Süresi dolmadığı hâlde ABD'de telifsiz olanlar: telifi yenilenmemiş, kaydedilmemiş veya bildirimi eksik.
    /// Nedeni Vikipedi'nin "List of films in the public domain in the United States" sayfasında yazanlar alındı.
    static let knownFree: Set<Int> = [
        1162155556,  // Africa Screams (1949)
        1215997699,  // Algiers (1938)
        127322864,  // Angel and the Badman (1947)
        76088407,  // The Animal Kingdom (1932)
        1682319407,  // Beat the Devil (1953)
        1843930166,  // Behind Office Doors (1931)
        1401055369,  // Bird of Paradise (1932)
        1429363804,  // Blood on the Sun (1945)
        733178451,  // Detour (1945)
        1547850771,  // D.O.A. (1949)
        767277074,  // Father's Little Dividend (1951)
        1688601907,  // Fear and Desire (1953)
        674069030,  // Go for Broke! (1951)
        1012557044,  // The Great Flamarion (1945)
        1391765555,  // Gulliver's Travels (1939)
        237838168,  // His Girl Friday (1940)
        1776153296,  // Kansas City Confidential (1952)
        84876151,  // Kept Husbands (1931)
        266802435,  // The Lady Refuses (1931)
        191645513,  // Letter of Introduction (1938)
        1152493821,  // Life with Father (1947)
        1083061537,  // The Little Princess (1939)
        968805283,  // Lonely Wives (1931)
        1967324118,  // Love Affair (1939)
        269083323,  // Love Laughs at Andy Hardy (1946)
        1937775706,  // Malice in the Palace (1949)
        1953475612,  // Meet John Doe (1941)
        195279014,  // Millie (1931)
        650689627,  // Mr. Imperium (1951)
        1475878861,  // My Favorite Brunette (1947)
        1484292954,  // Nothing Sacred (1937)
        1169634279,  // Of Human Bondage (1934)
        111069655,  // The Painted Hills (1951)
        1389497017,  // Penny Serenade (1941)
        1929675821,  // Rain (1932)
        41273057,  // Randy Rides Alone (1934)
        1375723210,  // Royal Wedding (1951)
        164562970,  // Santa Fe Trail (1940)
        1745562651,  // The Screaming Skull (1958)
        512879526,  // Second Chorus (1940)
        1536673213,  // Sinners in Paradise (1938)
        42270345,  // A Star Is Born (1937)
        110037460,  // The Strange Love of Martha Ivers (1946)
        381865284,  // The Stranger (1946)
        207153641,  // Suddenly (1954)
        328689251,  // Swing High, Swing Low (1937)
        774121724,  // Teenagers from Outer Space (1959)
        448293632,  // The Terror of Tiny Town (1938)
        539048567,  // Three Guys Named Mike (1951)
        1475635009,  // Till the Clouds Roll By (1946)
        898060400,  // Topper Returns (1941)
        1592376647,  // Vengeance Valley (1951)
        1180118762,  // Wives Under Suspicion (1938)
    ]

    struct Film: Decodable {
        let id: Int
        let name: String
        let artwork: URL?
        let fileExtension: String?
        let genre: String?
        let year: Int?
        let hasTMDBRecord: Bool

        enum CodingKeys: String, CodingKey {
            case name, genre, year, tmdb
            case id = "stream_id"
            case artwork = "stream_icon"
            case fileExtension = "container_extension"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = values.integer(.id), let name = values.text(.name) else { throw SourceError.unexpectedResponse }
            self.id = id
            self.name = name
            artwork = values.webURL(.artwork)
            fileExtension = values.text(.fileExtension)
            genre = values.text(.genre)
            year = values.integer(.year)
            hasTMDBRecord = (values.integer(.tmdb) ?? 0) > 0
        }
    }

    /// Bozuk bir kayıt listenin kalanını düşürmez.
    private struct Attempt: Decodable {
        let film: Film?

        init(from decoder: any Decoder) throws {
            film = try? Film(from: decoder)
        }
    }
}
