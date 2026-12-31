import Foundation
import Testing

@testable import StreamCore

@Suite struct SportsTests {
    private struct Server: HTTPFetching {
        static func event(_ id: Int, round: Int, time: String, home: String = "Gaziantep", away: String = "Galatasaray", score: String = "null", status: String = "NS") -> String {
            #"{"idEvent":"\#(id)","idLeague":"4339","strLeague":"Turkish Super Lig","strSeason":"2026-2027","intRound":"\#(round)","strTimestamp":"\#(time)","strStatus":"\#(status)","strPostponed":"no","strSport":"Soccer","idHomeTeam":"1","strHomeTeam":"\#(home)","strHomeTeamBadge":"https://a.test/1.png","intHomeScore":\#(score),"idAwayTeam":"2","strAwayTeam":"\#(away)","strAwayTeamBadge":null,"intAwayScore":\#(score)}"#
        }

        func data(for request: HTTPRequest) async throws -> Data {
            let url = request.url.absoluteString
            let next = Self.event(1, round: 17, time: "2027-01-15T17:00:00")
            let last = Self.event(2, round: 16, time: "2026-12-21T17:00:00", score: "\"1\"", status: "FT")
            let events =
                if url.contains("eventsnextleague") { [next] }
                else if url.contains("eventspastleague") { [last] }
                else if url.contains("r=17&") { [next, Self.event(3, round: 17, time: "2027-01-16T16:00:00")] }
                else if url.contains("r=16&") { [last, #"{"idEvent":"9"}"#] }
                else { [String]() }
            return Data((events.isEmpty ? #"{"events":null}"# : "{\"events\":[\(events.joined(separator: ","))]}").utf8)
        }
    }

    @Test func leagueListsBothWeeksOnce() async throws {
        let matches = try await SportsDirectory(http: Server()).matches(in: "4339")
        #expect(matches.map(\.id) == ["2", "1", "3"])
        let last = try #require(matches.first)
        #expect(last.score == "1 - 1" && last.state() == .finished && last.league == "Süper Lig")
        #expect(matches[1].start == (try Date("2027-01-15T17:00:00Z", strategy: .iso8601)))
        #expect(matches[1].score == nil && matches[1].hasTeam("2") && !matches[1].hasTeam("3"))
    }

    @Test func matchStateFollowsTheClock() async throws {
        let match = try await SportsDirectory(http: Server()).matches(in: "4339")[1]
        #expect(match.state(at: match.start - 60) == .waiting)
        #expect(match.state(at: match.start + 60) == .playing)
        #expect(match.state(at: match.start + 4 * 3600) == .finished)
    }

    @Test func findsTheMatchInTheGuide() async throws {
        let match = try await SportsDirectory(http: Server()).matches(in: "4339")[1]
        func programme(_ title: String, _ offset: Double) -> Programme {
            Programme(title: title, start: match.start + offset, end: match.start + offset + 7200)
        }
        #expect(match.isShown(by: programme("Trendyol Süper Lig: GAZİANTEP FK - GALATASARAY", -600)))
        #expect(!match.isShown(by: programme("Galatasaray (tekrar)", 5 * 3600)))
        #expect(!match.isShown(by: programme("Haberler", 0)))
        #expect(SportsMatch.shortName("Fenerbahçe Basketbol") == "fenerbahce")
    }

    @Test func teamKeepsItsLeagues() async throws {
        struct Search: HTTPFetching {
            func data(for request: HTTPRequest) async throws -> Data {
                Data(##"{"teams":[{"idTeam":"133804","strTeam":"Galatasaray","strSport":"Soccer","strBadge":"https://a.test/g.png","strColour1":"#A90432","idLeague":"4339","idLeague2":"4960","idLeague3":null},{"idTeam":"5","strTeam":"X","strSport":"Esports"}]}"##.utf8)
            }
        }
        let teams = try await SportsDirectory(http: Search()).teams(named: "Galatasaray")
        #expect(teams.map(\.name) == ["Galatasaray"] && teams.first?.leagues == ["4339", "4960"] && teams.first?.color == "#A90432")
    }

    @Test func calendarKeepsOnlyMatches() {
        let team = SportsTeam(id: "1", name: "Galatasaray", badge: nil, leagues: [])
        #expect(SportsMatch.isMatch(title: "Çorum FK - GALATASARAY", calendar: "Ev", teams: [team]))
        #expect(SportsMatch.isMatch(title: "Göztepe - Samsunspor", calendar: "Süper Lig Fikstürü", teams: []))
        #expect(SportsMatch.isMatch(title: "Arsenal vs Chelsea", calendar: "Ev", teams: []))
        #expect(SportsMatch.isMatch(title: "Halı saha maçı", calendar: "Ev", teams: []))
        #expect(!SportsMatch.isMatch(title: "Toplantı - Ahmet", calendar: "İş", teams: [team]))
        #expect(!SportsMatch.isMatch(title: "Diş hekimi", calendar: "Ev", teams: [team]))
    }
}

private struct OneAnswer: HTTPFetching {
    let body: String
    func data(for request: HTTPRequest) async throws -> Data { Data(body.utf8) }
}

@Suite struct RaceTests {
    @Test func readsRacesWithoutTeams() async throws {
        let body = #"""
            {"events":[{"idEvent":"1","strTimestamp":"2027-03-14T13:00:00","strEvent":"Bahrain Grand Prix","strSport":"Motorsport","idLeague":"4370","strSeason":"2027","intRound":"0","strHomeTeam":null,"strAwayTeam":null},
            {"idEvent":"2","strTimestamp":"2027-03-12T00:00:00","strEvent":"Bahrain Practice","idLeague":"4370","strSeason":"2027","intRound":"0","strHomeTeam":"","strAwayTeam":""}]}
            """#
        let races = try await SportsDirectory(http: OneAnswer(body: body)).nextAndLast(of: "x")
        #expect(races.map(\.title) == ["Bahrain Practice", "Bahrain Grand Prix"])
        #expect(races.map(\.hasClock) == [false, true])
        #expect(races.allSatisfy { $0.kind == .motor && !$0.hasSides })
        let race = races[1]
        #expect(race.isShown(by: Programme(title: "Formula 1 Yarış", start: race.start, end: race.start + 7200)))
        #expect(!race.isShown(by: Programme(title: "Ana Haber", start: race.start, end: race.start + 7200)))
        #expect(races[0].state(at: races[0].start + 3600) == .waiting)
    }

    @Test func groupsCoverEveryLeague() {
        #expect(SportsGroup.allCases.flatMap(\.leagues).count == SportsLeague.all.count)
        #expect(Set(SportsLeague.all.map(\.id)).count == SportsLeague.all.count)
        #expect(SportsLeague.Preset.turkey.leagues.contains("4339"))
    }
}
