import Foundation

/// Maçın canlı durumu: skor, dakika, olaylar ve istatistikler.
public struct MatchCenter: Equatable, Sendable {
    public struct Event: Identifiable, Equatable, Sendable {
        public let id: Int
        public let isHome: Bool
        public let minute: String
        public let kind: String
        public let player: String?
        /// Golde asist, değişiklikte çıkan oyuncu.
        public let other: String?
    }

    public struct Statistic: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public let name: String
        public let home: Double
        public let away: Double

        /// Oran olarak gelen değerler yüzdeyle yazılır.
        public var isShare: Bool {
            let key = name.lowercased()
            return (key.contains("possession") || key.contains("accuracy")) && max(home, away) <= 1
        }
    }

    public let id: Int
    public let leagueID: Int
    public let season: Int
    public let homeID: Int
    public let awayID: Int
    public let state: String
    public let minute: Int?
    public let score: String?
    public let penalties: String?
    public let events: [Event]
    public let statistics: [Statistic]

    public var isOver: Bool {
        ["Finished", "Finished after penalties", "Finished after extra time", "Cancelled", "Abandoned", "Awarded", "Postponed"].contains(state)
    }
}

public struct StandingsTable: Identifiable, Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Int
        public let position: Int
        public let name: String
        public let played: Int
        public let difference: Int
        public let points: Int
    }

    public var id: String { name }
    public let name: String
    public let rows: [Row]
}

public struct TeamLineup: Equatable, Sendable {
    public struct Player: Hashable, Sendable {
        public let name: String
        public let number: Int?
    }

    public let team: String
    public let formation: String
    public let starters: [Player]
    /// Kaleciden forvete sıra sıra.
    public let rows: [[Player]]
    public let substitutes: [Player]
}

/// Highlightly'nin futbol verisi. Kullanıcının kendi ücretsiz anahtarıyla çalışır, günde 100 istek hakkı vardır.
public struct MatchCenterClient: Sendable {
    private static let address = "https://soccer.highlightly.net"
    private let key: String
    private let http: any HTTPFetching

    public init(key: String, http: any HTTPFetching) {
        self.key = key
        self.http = http
    }

    /// Maçın Highlightly'deki numarası. Takım adları kaynaklar arasında biraz değişebildiği için saate de bakılır.
    public func find(_ match: SportsMatch) async throws -> Int? {
        guard match.kind == .football, match.hasSides else { return nil }
        let day = match.start.formatted(.iso8601.year().month().day())
        for (field, name) in [("homeTeamName", match.home.name), ("awayTeamName", match.away.name)] {
            let answer: List<Match> = try await get("matches", [URLQueryItem(name: "date", value: day), URLQueryItem(name: field, value: name)])
            if let found = answer.data.first(where: { Self.isSame($0, match) }) { return found.id }
        }
        return nil
    }

    public func center(_ id: Int) async throws -> MatchCenter {
        let answer: OneOrMany<Match> = try await get("matches/\(id)")
        guard let match = answer.first else { throw SourceError.unexpectedResponse }
        return Self.center(match)
    }

    public func standings(leagueID: Int, season: Int) async throws -> [StandingsTable] {
        let answer: Standings = try await get(
            "standings", [URLQueryItem(name: "leagueId", value: "\(leagueID)"), URLQueryItem(name: "season", value: "\(season)")])
        return (answer.groups ?? []).map { group in
            StandingsTable(
                name: group.name,
                rows: group.standings.map { row in
                    StandingsTable.Row(
                        id: row.team.id, position: row.position, name: row.team.name, played: row.total.games,
                        difference: row.total.scoredGoals - row.total.receivedGoals, points: row.points)
                })
        }
    }

    /// Ev sahibi ve deplasman kadrosu. Maça yaklaşık bir saat kala açıklanır, öncesinde boştur.
    public func lineups(_ id: Int) async throws -> [TeamLineup] {
        let answer: OneOrMany<Lineups> = try await get("lineups/\(id)")
        guard let lineups = answer.first else { return [] }
        return [lineups.homeTeam, lineups.awayTeam].compactMap { team in
            let starters = (team?.initialLineup ?? []).flatMap { $0 }
            guard let team, !starters.isEmpty else { return nil }
            func players(_ list: [Lineups.Player]) -> [TeamLineup.Player] { list.map { .init(name: $0.name, number: $0.number) } }
            return TeamLineup(
                team: team.name, formation: team.formation ?? "", starters: players(starters),
                rows: (team.initialLineup ?? []).filter { !$0.isEmpty }.map(players), substitutes: players(team.substitutes ?? []))
        }
    }

    // MARK: Yanıtlar

    private struct List<Item: Decodable>: Decodable { let data: [Item] }

    /// Belge tek öğe için hem nesne hem dizi gösteriyor, ikisi de okunur.
    private struct OneOrMany<Item: Decodable>: Decodable {
        let first: Item?

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let many = try? container.decode([Item].self) { first = many.first } else { first = try container.decode(Item.self) }
        }
    }

    private struct Team: Decodable {
        let id: Int
        let name: String
    }

    private struct Match: Decodable {
        struct League: Decodable {
            let id: Int
            let season: Int
        }
        struct State: Decodable {
            struct Score: Decodable {
                let current: String?
                let penalties: String?
            }
            let description: String
            let clock: Int?
            let score: Score?
        }
        struct Event: Decodable {
            let team: Team
            let time: String
            let type: String
            let player: String?
            let assist: String?
            let substituted: String?
        }
        struct Statistics: Decodable {
            struct Value: Decodable {
                let value: Double
                let displayName: String
            }
            let team: Team
            let statistics: [Value]
        }
        let id: Int
        let date: String
        let homeTeam: Team
        let awayTeam: Team
        let league: League
        let state: State
        let events: [Event]?
        let statistics: [Statistics]?
    }

    private struct Standings: Decodable {
        struct Group: Decodable {
            struct Row: Decodable {
                struct Total: Decodable {
                    let games: Int
                    let scoredGoals: Int
                    let receivedGoals: Int
                }
                let position: Int
                let points: Int
                let team: Team
                let total: Total
            }
            let name: String
            let standings: [Row]
        }
        let groups: [Group]?
    }

    private struct Lineups: Decodable {
        struct Player: Decodable {
            let name: String
            let number: Int?
        }
        struct Side: Decodable {
            let name: String
            let formation: String?
            let initialLineup: [[Player]]?
            let substitutes: [Player]?
        }
        let homeTeam: Side?
        let awayTeam: Side?
    }

    private static func isSame(_ found: Match, _ match: SportsMatch) -> Bool {
        func alike(_ first: String, _ second: String) -> Bool {
            let one = first.searchKey, two = second.searchKey
            return one.contains(SportsMatch.shortName(second)) || two.contains(SportsMatch.shortName(first))
        }
        guard let start = try? Date(String(found.date.prefix(19)) + "Z", strategy: .iso8601) else { return false }
        return abs(start.timeIntervalSince(match.start)) < 3 * 60 * 60
            && (alike(found.homeTeam.name, match.home.name) || alike(found.awayTeam.name, match.away.name))
    }

    private static func center(_ match: Match) -> MatchCenter {
        let events = (match.events ?? []).enumerated().map { index, event in
            let other = event.type == "Substitution" ? event.substituted : event.assist
            return MatchCenter.Event(
                id: index, isHome: event.team.id == match.homeTeam.id, minute: event.time, kind: event.type,
                player: event.player.flatMap { $0.isEmpty ? nil : $0 }, other: other.flatMap { $0.isEmpty ? nil : $0 })
        }
        let home = match.statistics?.first { $0.team.id == match.homeTeam.id }?.statistics ?? []
        let away = match.statistics?.first { $0.team.id == match.awayTeam.id }?.statistics ?? []
        var seen = Set<String>()
        let statistics = home.compactMap { value -> MatchCenter.Statistic? in
            guard seen.insert(value.displayName).inserted, let second = away.first(where: { $0.displayName == value.displayName }) else { return nil }
            return MatchCenter.Statistic(name: value.displayName, home: value.value, away: second.value)
        }
        return MatchCenter(
            id: match.id, leagueID: match.league.id, season: match.league.season, homeID: match.homeTeam.id, awayID: match.awayTeam.id,
            state: match.state.description, minute: match.state.clock, score: match.state.score?.current,
            penalties: match.state.score?.penalties, events: events, statistics: statistics)
    }

    private func get<Answer: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> Answer {
        guard var parts = URLComponents(string: "\(Self.address)/\(path)") else { throw SourceError.invalidAddress }
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw SourceError.invalidAddress }
        let data = try await http.data(for: HTTPRequest(url: url, headers: ["x-rapidapi-key": key, "Accept": "application/json"]))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SourceError.unexpectedResponse }
        return answer
    }
}
