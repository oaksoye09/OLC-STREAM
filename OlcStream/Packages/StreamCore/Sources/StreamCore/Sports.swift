import Foundation

public struct SportsTeam: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let badge: URL?
    /// "#A90432" biçiminde.
    public let color: String?
    /// Oynadığı ligler, kendi ligi başta.
    public let leagues: [String]

    public init(id: String, name: String, badge: URL?, color: String? = nil, leagues: [String]) {
        self.id = id
        self.name = name
        self.badge = badge
        self.color = color
        self.leagues = leagues
    }
}

/// Spor dalı. Sayfanın üstündeki seçim ve kartların rengi buna bakar.
public enum SportsKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case football, basketball, motor, tennis

    public var id: Self { self }

    public var name: String {
        switch self {
        case .football: tr("Futbol")
        case .basketball: tr("Basketbol")
        case .motor: tr("Motor sporları")
        case .tennis: tr("Tenis")
        }
    }
}

/// Lig seçimi sayfasındaki başlıklar.
public enum SportsGroup: String, CaseIterable, Identifiable, Sendable {
    case turkey = "Türkiye"
    case europe = "Avrupa kupaları ve milli takımlar"
    case big = "Büyük ligler"
    case other = "Diğer ligler"
    case basketball = "Basketbol"
    case motor = "Motor sporları"
    case tennis = "Tenis"

    public var id: Self { self }
    public var leagues: [SportsLeague] { SportsLeague.all.filter { $0.group == self } }
}

public struct SportsLeague: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let group: SportsGroup
    public let kind: SportsKind

    init(_ id: String, _ name: String, _ group: SportsGroup, _ kind: SportsKind = .football) {
        self.id = id
        self.name = name
        self.group = group
        self.kind = kind
    }

    public var isBasketball: Bool { kind == .basketball }
    /// Yarış ve teniste favori olacak takım yoktur.
    public var hasTeams: Bool { kind == .football || kind == .basketball }

    public static let all: [SportsLeague] = [
        SportsLeague("4339", tr("Süper Lig"), .turkey),
        SportsLeague("4960", tr("Türkiye Kupası"), .turkey),
        SportsLeague("4676", "1. Lig", .turkey),
        SportsLeague("4480", tr("Şampiyonlar Ligi"), .europe),
        SportsLeague("4481", tr("Avrupa Ligi"), .europe),
        SportsLeague("5071", tr("Konferans Ligi"), .europe),
        SportsLeague("4490", tr("Uluslar Ligi"), .europe),
        SportsLeague("4429", tr("Dünya Kupası"), .europe),
        SportsLeague("4328", tr("Premier Lig"), .big),
        SportsLeague("4335", "La Liga", .big),
        SportsLeague("4331", "Bundesliga", .big),
        SportsLeague("4332", "Serie A", .big),
        SportsLeague("4334", "Ligue 1", .big),
        SportsLeague("4482", tr("İngiltere Federasyon Kupası"), .big),
        SportsLeague("4483", tr("İspanya Kral Kupası"), .big),
        SportsLeague("4337", "Eredivisie", .other),
        SportsLeague("4344", tr("Portekiz Ligi"), .other),
        SportsLeague("4338", tr("Belçika Ligi"), .other),
        SportsLeague("4330", tr("İskoçya Ligi"), .other),
        SportsLeague("4336", tr("Yunanistan Ligi"), .other),
        SportsLeague("4668", tr("Suudi Arabistan Ligi"), .other),
        SportsLeague("4351", tr("Brezilya Ligi"), .other),
        SportsLeague("4406", tr("Arjantin Ligi"), .other),
        SportsLeague("4346", "MLS", .other),
        SportsLeague("4329", "Championship", .other),
        SportsLeague("4475", tr("Basketbol Süper Ligi"), .basketball, .basketball),
        SportsLeague("4546", "EuroLeague", .basketball, .basketball),
        SportsLeague("4387", "NBA", .basketball, .basketball),
        SportsLeague("4370", "Formula 1", .motor, .motor),
        SportsLeague("4407", "MotoGP", .motor, .motor),
        SportsLeague("4464", tr("ATP (erkekler)"), .tennis, .tennis),
        SportsLeague("4517", tr("WTA (kadınlar)"), .tennis, .tennis),
    ]

    /// Tek dokunuşla seçilen takımlar.
    public enum Preset: String, CaseIterable, Identifiable, Sendable {
        case all = "Hepsi"
        case big = "Büyük ligler"
        case turkey = "Yalnız Türkiye"

        public var id: Self { self }

        public var leagues: [String] {
            switch self {
            case .all: SportsLeague.all.map(\.id)
            case .big: SportsLeague.all.filter { [.turkey, .europe, .big, .basketball].contains($0.group) }.map(\.id)
            case .turkey: SportsLeague.all.filter { $0.group == .turkey }.map(\.id) + ["4475"]
            }
        }
    }

    public static func known(_ id: String) -> SportsLeague? { all.first { $0.id == id } }
}

public struct SportsMatch: Codable, Hashable, Identifiable, Sendable {
    public struct Side: Codable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let badge: URL?
        public let score: Int?
    }

    public enum State: Sendable { case waiting, playing, finished, postponed }

    public let id: String
    public let leagueID: String
    /// Kaynağın yazdığı ad, listemizde olmayan ligler için.
    public let leagueName: String
    public let season: String
    public let round: Int
    public let start: Date
    public let home: Side
    public let away: Side
    let status: String
    let isPostponed: Bool
    let isBasketballGame: Bool
    /// Yarış gibi iki tarafı olmayan karşılaşmanın adı.
    var event: String? = nil

    public var league: String { SportsLeague.known(leagueID)?.name ?? leagueName }
    public var isBasketball: Bool { isBasketballGame }
    public var kind: SportsKind { SportsLeague.known(leagueID)?.kind ?? (isBasketball ? .basketball : .football) }
    /// İki takım arasında mı. Yarış ve tenis tek adla gelir.
    public var hasSides: Bool { event == nil }
    public var title: String { event ?? "\(home.name) – \(away.name)" }
    /// Kaynak, saati belli olmayan yarışlara gece yarısını yazar.
    public var hasClock: Bool { hasSides || Int(start.timeIntervalSince1970) % (24 * 60 * 60) != 0 }

    public func hasTeam(_ id: String) -> Bool { home.id == id || away.id == id }

    public func state(at date: Date = .now) -> State {
        if isPostponed { return .postponed }
        if ["FT", "AET", "PEN", "AP", "AOT", "MATCH FINISHED"].contains(status.uppercased()) { return .finished }
        if date < start { return .waiting }
        // Saati bilinmeyen yarış, günü bitene kadar beklenir.
        if !hasClock { return date < start.addingTimeInterval(24 * 60 * 60) ? .waiting : .finished }
        // Kaynak sonucu geç yazabilir, üç saatten sonra maç sürmüyordur.
        return date < start.addingTimeInterval(3 * 60 * 60) ? .playing : .finished
    }

    /// Skor bilinmiyorsa yoktur.
    public var score: String? {
        guard let first = home.score, let second = away.score else { return nil }
        return "\(first) - \(second)"
    }
}

/// TheSportsDB'nin herkese açık, ücretsiz maç listesi. Ücretsiz kullanımda dakikada 30 istek hakkı vardır.
public struct SportsDirectory: Sendable {
    private static let address = "https://www.thesportsdb.com/api/v1/json/123/"
    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// Yalnızca futbol ve basketbol takımları.
    public func teams(named name: String) async throws -> [SportsTeam] {
        let answer: Teams = try await fetch("searchteams.php?t=\(name.percentEncoded)")
        return (answer.teams?.elements ?? []).filter { ["Soccer", "Basketball"].contains($0.sport) }.map(\.team)
    }

    /// Takımın sıradaki ve son maçı, hangi kupada olursa olsun.
    public func nextAndLast(of team: String) async throws -> [SportsMatch] {
        async let last = try? events("eventslast.php?id=\(team.percentEncoded)")
        let next = try await events("eventsnext.php?id=\(team.percentEncoded)")
        return Self.unique(next + (await last ?? []))
    }

    /// Ligin son ve sıradaki haftaları. `isWide` bir önceki ve bir sonraki haftayı da alır.
    public func matches(in league: String, isWide: Bool = false) async throws -> [SportsMatch] {
        let id = league.percentEncoded
        let next = try await events("eventsnextleague.php?id=\(id)").first
        let last = try await events("eventspastleague.php?id=\(id)").first
        var found = [next, last].compactMap { $0 }
        var rounds: [(season: String, round: Int)] = []
        func add(_ match: SportsMatch?, _ step: Int) {
            guard let match, match.round > 0 else { return }
            let round = match.round + step
            // Eleme turlarının numarası 100'den büyüktür, birer birer ilerlemez.
            guard round > 0, step == 0 || round < 60, !rounds.contains(where: { $0.season == match.season && $0.round == round }) else { return }
            rounds.append((match.season, round))
        }
        add(next, 0)
        add(last, 0)
        if isWide {
            add(next, 1)
            add(last, -1)
        }
        for (season, round) in rounds {
            // Bir hafta gelmezse ötekiler yine gösterilir.
            found += (try? await events("eventsround.php?id=\(id)&r=\(round)&s=\(season.percentEncoded)")) ?? []
        }
        if rounds.isEmpty, let next {
            // Haftası olmayan liglerde (NBA) günün maçları.
            found += (try? await events("eventsday.php?d=\(Self.day(next.start))&l=\(id)")) ?? []
        }
        try Task.checkCancellation()
        return Self.unique(found)
    }

    /// Maçı veren kanallar. Ücretsiz kaynak maç başına en çok birkaç kanal yazar.
    public func stations(of match: String) async throws -> [MatchStation] {
        let answer: Stations = try await fetch("lookuptv.php?id=\(match.percentEncoded)")
        return (answer.tvevent?.elements ?? []).map { MatchStation(name: $0.strChannel, country: $0.strCountry ?? "") }
    }

    /// Aynı maç birden fazla listeden gelebilir. Tarih sırasıyla.
    public static func unique(_ matches: [SportsMatch]) -> [SportsMatch] {
        var known = Set<String>()
        return matches.filter { known.insert($0.id).inserted }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    private static func day(_ date: Date) -> String { date.formatted(.iso8601.year().month().day()) }

    private func events(_ path: String) async throws -> [SportsMatch] {
        let answer: Events = try await fetch(path)
        return (answer.events ?? answer.results)?.elements.map(\.match) ?? []
    }

    private func fetch<Response: Decodable>(_ path: String) async throws -> Response {
        try await SportsQueue.shared.wait()
        guard let url = URL(string: Self.address + path) else { throw SourceError.invalidAddress }
        let data = try await http.data(for: HTTPRequest(url: url))
        guard let answer = try? JSONDecoder().decode(Response.self, from: data) else { throw SourceError.unexpectedResponse }
        return answer
    }

    private struct Teams: Decodable { let teams: LossyList<Team>? }

    private struct Team: Decodable {
        let team: SportsTeam
        let sport: String

        private enum CodingKeys: String, CodingKey {
            case idTeam, strTeam, strSport, strBadge, strColour1
            case idLeague, idLeague2, idLeague3, idLeague4, idLeague5
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = values.text(.idTeam), let name = values.text(.strTeam) else { throw SourceError.unexpectedResponse }
            let leagues = [CodingKeys.idLeague, .idLeague2, .idLeague3, .idLeague4, .idLeague5].compactMap { values.text($0) }.filter { !$0.isEmpty }
            team = SportsTeam(id: id, name: name, badge: values.webURL(.strBadge), color: values.text(.strColour1), leagues: leagues)
            sport = values.text(.strSport) ?? ""
        }
    }

    private struct Stations: Decodable {
        struct Station: Decodable {
            let strChannel: String
            let strCountry: String?
        }
        let tvevent: LossyList<Station>?
    }

    private struct Events: Decodable {
        let events: LossyList<Event>?
        let results: LossyList<Event>?
    }

    private struct Event: Decodable {
        let match: SportsMatch

        private enum CodingKeys: String, CodingKey {
            case idEvent, idLeague, strLeague, strSeason, intRound, strTimestamp, strStatus, strPostponed, strSport, strEvent
            case idHomeTeam, strHomeTeam, strHomeTeamBadge, intHomeScore, idAwayTeam, strAwayTeam, strAwayTeamBadge, intAwayScore
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            // Saat evrensel saattir, sonunda bölge yazmaz.
            let sides = [values.text(.strHomeTeam), values.text(.strAwayTeam)].compactMap { $0 }.filter { !$0.isEmpty }
            let event = sides.count == 2 ? nil : values.text(.strEvent)
            guard let id = values.text(.idEvent), sides.count == 2 || !(event ?? "").isEmpty,
                let time = values.text(.strTimestamp), let start = try? Date(String(time.prefix(19)) + "Z", strategy: .iso8601)
            else { throw SourceError.unexpectedResponse }
            match = SportsMatch(
                id: id, leagueID: values.text(.idLeague) ?? "", leagueName: values.text(.strLeague) ?? "",
                season: values.text(.strSeason) ?? "", round: values.integer(.intRound) ?? 0, start: start,
                home: .init(id: values.text(.idHomeTeam) ?? "", name: sides.count == 2 ? sides[0] : event ?? "", badge: values.webURL(.strHomeTeamBadge), score: values.integer(.intHomeScore)),
                away: .init(id: values.text(.idAwayTeam) ?? "", name: sides.count == 2 ? sides[1] : "", badge: values.webURL(.strAwayTeamBadge), score: values.integer(.intAwayScore)),
                status: values.text(.strStatus) ?? "", isPostponed: values.text(.strPostponed) == "yes",
                isBasketballGame: values.text(.strSport) == "Basketball", event: event)
        }
    }
}

/// Ücretsiz hakkı aşmamak için dakikada en çok 25 istek geçirir, fazlası sırasını bekler.
actor SportsQueue {
    static let shared = SportsQueue()
    private var sent: [Date] = []

    func wait() async throws {
        while true {
            sent.removeAll { $0.timeIntervalSinceNow < -60 }
            guard sent.count >= 25, let first = sent.first else { break }
            try await Task.sleep(for: .seconds(max(0.2, 60 + first.timeIntervalSinceNow)))
        }
        sent.append(.now)
    }
}

extension SportsMatch {
    /// Yayın akışındaki program bu maç olabilir mi: iki takımdan biri adında geçer ve saatler örtüşür.
    public func isShown(by programme: Programme) -> Bool {
        guard programme.start < start.addingTimeInterval(30 * 60), programme.end > start.addingTimeInterval(15 * 60) else { return false }
        let title = programme.title.searchKey
        guard hasSides else {
            // Yarış ve tenis yayın akışında takım adıyla değil dalın adıyla geçer.
            let words: [String] =
                switch leagueID {
                case "4370": ["formula 1", "f1"]
                case "4407": ["motogp", "moto gp"]
                default: ["tenis", "atp", "wta"]
                }
            return hasClock && words.contains(where: title.contains)
        }
        return [home.name, away.name].contains { title.contains(Self.shortName($0)) }
    }

    /// "Fenerbahçe Basketbol" ve "KK Partizan" için "fenerbahce" ve "partizan".
    static func shortName(_ name: String) -> String {
        let words = name.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let common: Set<String> = ["basketbol", "basketball", "istanbul", "united", "city", "athletic", "sporting", "real"]
        return words.filter { !common.contains($0) }.max { $0.count < $1.count } ?? name.searchKey
    }
}

extension SportsMatch {
    /// Telefonun takvimindeki kayıt bir maç mı. Toplantılar karışmasın diye yalnızca çizgiye bakılmaz.
    public static func isMatch(title: String, calendar: String, teams: [SportsTeam]) -> Bool {
        let name = title.searchKey
        if teams.contains(where: { name.contains(shortName($0.name)) }) { return true }
        if name.contains(" vs ") || name.contains(" vs. ") { return true }
        let hasSides = [" - ", " – ", " v "].contains(where: name.contains)
        let words = ["mac", "spor", "fikstur", "fixture", "futbol", "football", "soccer", "basket", "lig", "league", "maci"]
        let source = calendar.searchKey.split { !$0.isLetter }.map(String.init)
        return (hasSides && source.contains { word in words.contains { word.hasPrefix($0) } })
            || name.split { !$0.isLetter }.contains { ["mac", "maci", "derbi"].contains($0) }
    }
}
