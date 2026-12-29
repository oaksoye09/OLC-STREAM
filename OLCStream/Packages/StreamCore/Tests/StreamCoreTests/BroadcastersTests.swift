import Testing

@testable import StreamCore

@Suite struct BroadcastersTests {
    @Test func findsChannelsOfTheLeague() {
        let names = ["TR: beIN Sports 1 HD", "TR: beIN Sports Haber", "TR: S SPORT 2 FHD", "TR: S SPORT+ PLUS 1", "TRT Spor", "TRT 1 HD", "TRT 2", "A SPOR", "beIN Movies"]
        let channels = names.map { MediaItem(id: $0, kind: .live, name: $0, categoryID: "") }
        let found = SportsLeague.likelyChannels(among: channels).mapValues { $0.map(\.name) }
        #expect(found["4339"] == ["TR: beIN Sports 1 HD"])
        #expect(found["4335"] == ["TR: S SPORT 2 FHD", "TR: S SPORT+ PLUS 1"])
        #expect(found["4480"] == ["TRT 1 HD", "TRT Spor"])
        #expect(found["4960"] == ["A SPOR"])
    }

    @Test func everyLeagueHasABroadcaster() {
        for league in SportsLeague.all { #expect(Broadcaster.byLeague[league.id]?.isEmpty == false) }
    }
}
