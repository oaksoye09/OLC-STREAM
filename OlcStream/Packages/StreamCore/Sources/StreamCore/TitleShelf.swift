import Foundation

/// Ana sayfadaki bir afiş sırası.
public struct TitleShelf: Hashable, Identifiable, Sendable {
    public enum Content: Hashable, Sendable {
        case popular
        /// Bugün en çok ilgi görenler. Anahtarsız katalogda popüler listesidir.
        case today
        case topRated
        case new(year: Int)
        case turkish
        case genre(Genre)
        /// TMDB'deki İngilizce anahtar kelime.
        case topic(String)
    }

    public var id: String { "\(kind.rawValue)-\(title)" }
    public let emoji: String
    public let title: String
    public let kind: MediaKind
    public let content: Content

    /// Ana sayfadaki numaralı sıralar.
    public static let moviesOfToday = TitleShelf(emoji: "🔥", title: tr("Bugünün popüler filmleri"), kind: .movie, content: .today)
    public static let seriesOfToday = TitleShelf(emoji: "🔥", title: tr("Bugünün popüler dizileri"), kind: .series, content: .today)

    /// `hasTMDBKey` olmadan konular ve yerli yapımlar gösterilemez, çünkü anahtarsız katalog bunları ayırmaz.
    public static func all(hasTMDBKey: Bool, year: Int) -> [TitleShelf] {
        var shelves = [
            TitleShelf(emoji: "🔥", title: tr("Popüler filmler"), kind: .movie, content: .popular),
            TitleShelf(emoji: "🔥", title: tr("Popüler diziler"), kind: .series, content: .popular),
            // Anahtarsız katalogdaki liste puana göre sıralı değildir.
            TitleShelf(
                emoji: "⭐️", title: hasTMDBKey ? tr("En yüksek puanlı filmler") : tr("Öne çıkan filmler"), kind: .movie,
                content: .topRated),
            TitleShelf(
                emoji: "⭐️", title: hasTMDBKey ? tr("En yüksek puanlı diziler") : tr("Öne çıkan diziler"), kind: .series,
                content: .topRated),
            TitleShelf(emoji: "🎬", title: tr("Yeni çıkan filmler"), kind: .movie, content: .new(year: year)),
            TitleShelf(emoji: "🎬", title: tr("Yeni çıkan diziler"), kind: .series, content: .new(year: year)),
        ]
        if hasTMDBKey {
            shelves += [
                TitleShelf(emoji: "🇹🇷", title: tr("Yerli filmler"), kind: .movie, content: .turkish),
                TitleShelf(emoji: "📺", title: tr("Yerli diziler"), kind: .series, content: .turkish),
            ]
        }
        shelves += genres.filter { hasTMDBKey || $0.1 != .music }.map {
            TitleShelf(emoji: $0.0, title: $0.1.rawValue, kind: .movie, content: .genre($0.1))
        }
        if hasTMDBKey {
            shelves += topics.map { TitleShelf(emoji: $0.0, title: $0.1, kind: .movie, content: .topic($0.2)) }
        }
        return shelves
    }

    /// "Tümünü gör" ekranında seçilebilen sıralar. Türler dizilerde de seçilebilir.
    public static func choices(for kind: MediaKind, hasTMDBKey: Bool, year: Int) -> [TitleShelf] {
        let shelves = all(hasTMDBKey: hasTMDBKey, year: year)
        guard kind == .series else { return shelves.filter { $0.kind == kind } }
        return shelves.filter { $0.kind == .series } + shelves.compactMap { shelf in
            guard case .genre(let genre) = shelf.content, !hasTMDBKey || genre.tmdbID(.series) != nil else { return nil }
            return TitleShelf(emoji: shelf.emoji, title: shelf.title, kind: .series, content: shelf.content)
        }
    }

    private static let genres: [(String, Genre)] = [
        ("💥", .action), ("😂", .comedy), ("🎭", .drama), ("👻", .horror), ("🕵️", .mystery), ("❤️", .romance),
        ("🚀", .scienceFiction), ("🧙", .fantasy), ("😱", .thriller), ("🎨", .animation), ("👨‍👩‍👧", .family),
        ("🗺️", .adventure), ("🚔", .crime), ("⚔️", .war), ("🤠", .western), ("🎥", .documentary), ("🎵", .music),
        ("📜", .history),
    ]

    private static let topics: [(String, String, String)] = [
        ("🧟", tr("Zombi"), "zombie"), ("🎯", tr("Gerçek hikâyeler"), "based on true story"), ("👽", tr("Uzaylılar"), "alien"),
        ("⏳", tr("Zaman yolculuğu"), "time travel"), ("🌌", tr("Paralel evrenler"), "parallel universe"),
        ("🤖", tr("Yapay zekâ"), "artificial intelligence (a.i.)"), ("💻", tr("Sanal gerçeklik"), "virtual reality"),
        ("🌑", tr("Kıyamet sonrası"), "post-apocalyptic future"), ("🦠", tr("Salgın"), "pandemic"), ("🧛", tr("Vampir"), "vampire"),
        ("😈", tr("Şeytan"), "demon"), ("🔮", tr("Lanet"), "curse"), ("🧙‍♀️", tr("Cadılar"), "witch"), ("👹", tr("Canavarlar"), "monster"),
        ("🦸", tr("Süper kahramanlar"), "superhero"), ("🏕️", tr("Hayatta kalma"), "survival"), ("🧠", tr("Hafıza kaybı"), "amnesia"),
        ("🌋", tr("Doğal afetler"), "natural disaster"), ("✈️", tr("Uçak kazaları"), "airplane crash"),
        ("💰", tr("Soygun"), "heist"), ("🕴️", tr("Mafya"), "mafia"), ("🔪", tr("Seri katiller"), "serial killer"),
        ("🔒", tr("Hapishane"), "prison"), ("🥷", tr("Suikastçılar"), "assassin"), ("🕶️", tr("Casuslar"), "spy"),
    ]
}

/// Ana sayfa sıralarını doldurur. Kullanıcı TMDB anahtarı eklediyse Türkçe ad ve afişler oradan gelir.
public struct TitleCatalog: Sendable {
    public let guide: TitleGuide
    private let tmdb: TMDBClient?

    public init(http: any HTTPFetching, tmdbKey: String) {
        guide = TitleGuide(http: http)
        let key = tmdbKey.trimmingCharacters(in: .whitespacesAndNewlines)
        tmdb = key.isEmpty ? nil : TMDBClient(key: key, http: http)
    }

    public var hasTMDBKey: Bool { tmdb != nil }

    /// Oyuncunun TMDB'deki yapımları. Anahtar yoksa veya oyuncu orada yoksa boş döner.
    public func works(of actor: String) async throws -> [TitleInfo] {
        try await tmdb?.works(of: actor) ?? []
    }

    /// `page` sıfırdan başlar. Liste bittiğinde boş döner.
    public func titles(of shelf: TitleShelf, page: Int = 0) async throws -> [TitleInfo] {
        if let tmdb { return try await tmdb.titles(shelf.content, shelf.kind, page: page) }
        return try await guide.titles(shelf.content, shelf.kind, page: page) ?? []
    }

    /// Yayın akışında yazan filmin bilgisi. Türkçe adlar ancak TMDB anahtarıyla bulunur.
    public func film(named name: String) async throws -> TitleInfo? {
        let hint = TitleHint(names: [name])
        if let tmdb, let wanted = hint.names.first, let film = try await tmdb.film(named: wanted, year: hint.year) {
            return try await complete(film)
        }
        return try await guide.find(hint, kind: .movie)
    }

    /// Türkçe konu. Yalnızca TMDB anahtarıyla bulunur.
    public func turkishPlot(of info: TitleInfo) async -> String? {
        guard let tmdb, let id = info.tmdbID else { return nil }
        return try? await tmdb.plot(of: id, info.kind)
    }

    /// Filmden sahneler. TMDB anahtarı yoksa yalnızca bilinen arka plan resmi döner.
    public func scenes(of info: TitleInfo) async -> [URL] {
        if let tmdb, let id = info.tmdbID, let scenes = try? await tmdb.scenes(of: id, info.kind), !scenes.isEmpty {
            return scenes
        }
        return [info.backgroundURL].compactMap { $0 }
    }

    /// Konusu bulunabiliyorsa Türkçe olan bilgi. IMDb puanı değişmez.
    public func inTurkish(_ info: TitleInfo) async -> TitleInfo {
        var info = info
        if let plot = await turkishPlot(of: info) { info.plot = plot }
        return info
    }

    /// Listedeki özet bilgiyi oyuncular, IMDb puanı ve fragmanla tamamlar.
    public func complete(_ title: TitleInfo) async throws -> TitleInfo {
        guard let tmdb, let id = title.tmdbID, title.id.hasPrefix("tmdb:") else {
            let info = try await guide.info(title.id, kind: title.kind)
            // Türkçe adı bilinen yapım o adla kalır, hesaplarda iki adla da aranır.
            return title.originalName == nil ? info : info.localized(by: title)
        }
        guard let imdbID = try await tmdb.imdbID(of: id, title.kind) else { return title }
        return try await guide.info(imdbID, kind: title.kind).localized(by: title)
    }
}

extension TitleInfo {
    /// Türkçe ad, konu ve afiş korunur, kalanı bu bilgiden gelir.
    fileprivate func localized(by title: TitleInfo) -> TitleInfo {
        TitleInfo(
            id: id, kind: kind, name: title.name, year: title.year ?? year, posterURL: title.posterURL ?? posterURL,
            backgroundURL: title.backgroundURL ?? backgroundURL, logoURL: nil, rating: rating,
            plot: title.plot ?? plot, genres: genres, cast: cast, runtime: runtime, tmdbID: title.tmdbID ?? tmdbID,
            trailerID: trailerID, originalName: name, directors: directors)
    }
}
