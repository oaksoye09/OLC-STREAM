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

public struct SportsLeague: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let isBasketball: Bool

    public static let all: [SportsLeague] = [
        SportsLeague(id: "4339", name: "Süper Lig", isBasketball: false),
        SportsLeague(id: "4960", name: "Türkiye Kupası", isBasketball: false),
        SportsLeague(id: "4676", name: "1. Lig", isBasketball: false),
        SportsLeague(id: "4480", name: "Şampiyonlar Ligi", isBasketball: false),
        SportsLeague(id: "4481", name: "Avrupa Ligi", isBasketball: false),
        SportsLeague(id: "5071", name: "Konferans Ligi", isBasketball: false),
        SportsLeague(id: "4328", name: "Premier Lig", isBasketball: false),
        SportsLeague(id: "4335", name: "La Liga", isBasketball: false),
        SportsLeague(id: "4331", name: "Bundesliga", isBasketball: false),
        SportsLeague(id: "4332", name: "Serie A", isBasketball: false),
        SportsLeague(id: "4334", name: "Ligue 1", isBasketball: false),
        SportsLeague(id: "4475", name: "Basketbol Süper Ligi", isBasketball: true),
        SportsLeague(id: "4546", name: "EuroLeague", isBasketball: true),
        SportsLeague(id: "4387", name: "NBA", isBasketball: true),
    ]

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

    public var league: String { SportsLeague.known(leagueID)?.name ?? leagueName }
    public var isBasketball: Bool { isBasketballGame }
    public var title: String { "\(home.name) – \(away.name)" }

    public func hasTeam(_ id: String) -> Bool { home.id == id || away.id == id }

    public func state(at date: Date = .now) -> State {
        if isPostponed { return .postponed }
        if ["FT", "AET", "PEN", "AP", "AOT", "MATCH FINISHED"].contains(status.uppercased()) { return .finished }
        if date < start { return .waiting }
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

    private struct Events: Decodable {
        let events: LossyList<Event>?
        let results: LossyList<Event>?
    }

    private struct Event: Decodable {
        let match: SportsMatch

        private enum CodingKeys: String, CodingKey {
            case idEvent, idLeague, strLeague, strSeason, intRound, strTimestamp, strStatus, strPostponed, strSport
            case idHomeTeam, strHomeTeam, strHomeTeamBadge, intHomeScore, idAwayTeam, strAwayTeam, strAwayTeamBadge, intAwayScore
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            // Saat evrensel saattir, sonunda bölge yazmaz.
            guard let id = values.text(.idEvent), let home = values.text(.strHomeTeam), let away = values.text(.strAwayTeam),
                let time = values.text(.strTimestamp), let start = try? Date(String(time.prefix(19)) + "Z", strategy: .iso8601)
            else { throw SourceError.unexpectedResponse }
            match = SportsMatch(
                id: id, leagueID: values.text(.idLeague) ?? "", leagueName: values.text(.strLeague) ?? "",
                season: values.text(.strSeason) ?? "", round: values.integer(.intRound) ?? 0, start: start,
                home: .init(id: values.text(.idHomeTeam) ?? "", name: home, badge: values.webURL(.strHomeTeamBadge), score: values.integer(.intHomeScore)),
                away: .init(id: values.text(.idAwayTeam) ?? "", name: away, badge: values.webURL(.strAwayTeamBadge), score: values.integer(.intAwayScore)),
                status: values.text(.strStatus) ?? "", isPostponed: values.text(.strPostponed) == "yes",
                isBasketballGame: values.text(.strSport) == "Basketball")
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
