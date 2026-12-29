import Foundation
import Testing

@testable import StreamCore

@Suite struct MatchCenterTests {
    /// Takımlar yalnızca deplasman adıyla bulunur.
    private struct Server: HTTPFetching {
        static let match = #"""
            {"id":7,"round":"R","date":"2026-12-29T18:00:00.000Z","homeTeam":{"id":1,"name":"Wrexham"},"awayTeam":{"id":2,"name":"Blackburn"},
            "league":{"id":40,"season":2026,"name":"Championship"},"state":{"description":"First half","clock":6,"score":{"current":"1 - 0","penalties":null}},
            "events":[{"team":{"id":1,"name":"Wrexham"},"time":"5","type":"Goal","player":"A","assist":"","substituted":""},
            {"team":{"id":2,"name":"Blackburn"},"time":"6","type":"Substitution","player":"B","assist":null,"substituted":"C"}],
            "statistics":[{"team":{"id":2,"name":"Blackburn"},"statistics":[{"value":0.72,"displayName":"Possession"}]},
            {"team":{"id":1,"name":"Wrexham"},"statistics":[{"value":0.28,"displayName":"Possession"},{"value":3,"displayName":"Corners"}]}]}
            """#

        func data(for request: HTTPRequest) async throws -> Data {
            #expect(request.headers["x-rapidapi-key"] == "anahtar")
            let url = request.url.absoluteString
            switch request.url.path {
            case "/matches": return Data(#"{"data":[\#(url.contains("awayTeamName") ? Self.match : "")]}"#.utf8)
            case "/matches/7": return Data("[\(Self.match)]".utf8)
            case "/standings":
                return Data(#"{"groups":[{"name":"Lig","standings":[{"position":1,"points":39,"team":{"id":1,"name":"Wrexham"},"total":{"games":16,"wins":12,"draws":3,"loses":1,"scoredGoals":38,"receivedGoals":20}}]}],"league":{}}"#.utf8)
            case "/lineups/7":
                return Data(#"{"homeTeam":{"name":"Wrexham","formation":"4-4-2","initialLineup":[[{"name":"K","number":1}],[{"name":"D","number":2}]],"substitutes":[]},"awayTeam":{"name":"Blackburn","formation":"","initialLineup":[],"substitutes":[]}}"#.utf8)
            default: throw SourceError.httpStatus(404)
            }
        }
    }

    private let client = MatchCenterClient(key: "anahtar", http: Server())

    private func match(hour: Int) throws -> SportsMatch {
        let start = try Date("2026-12-29T\(hour):00:00Z", strategy: .iso8601)
        return SportsMatch(
            id: "1", leagueID: "4329", leagueName: "", season: "", round: 1, start: start,
            home: .init(id: "a", name: "Wrexham AFC", badge: nil, score: nil), away: .init(id: "b", name: "Blackburn Rovers", badge: nil, score: nil),
            status: "", isPostponed: false, isBasketballGame: false)
    }

    @Test func findsTheSameMatch() async throws {
        #expect(try await client.find(match(hour: 18)) == 7)
        #expect(try await client.find(match(hour: 11)) == nil)
    }

    @Test func readsLiveState() async throws {
        let center = try await client.center(7)
        #expect(center.score == "1 - 0" && center.minute == 6 && !center.isOver)
        #expect(center.events.map(\.isHome) == [true, false])
        #expect(center.events.map(\.other) == [nil, "C"])
        // Yalnızca iki takımda da olan değerler karşılaştırılır.
        #expect(center.statistics.map(\.name) == ["Possession"])
        #expect(center.statistics.first?.home == 0.28 && center.statistics.first?.isShare == true)
    }

    @Test func readsTableAndLineups() async throws {
        let row = try #require(try await client.standings(leagueID: 40, season: 2026).first?.rows.first)
        #expect(row.difference == 18 && row.points == 39 && row.played == 16)
        let lineups = try await client.lineups(7)
        #expect(lineups.map(\.team) == ["Wrexham"])
        #expect(lineups.first?.starters.map(\.name) == ["K", "D"])
    }
}
