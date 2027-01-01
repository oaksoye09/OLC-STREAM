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
        let first = SportsLeague.firstChannels(among: channels)
        #expect(first["beIN Sports"]?.name == "TR: beIN Sports 1 HD")
        #expect(first["A Spor"]?.name == "A SPOR")
        #expect(first["ATV"] == nil)
    }

    /// Yalnızca Türkiye'deki yayıncısı bilinen ligler. Ötekilerde olası kanal yazılmaz.
    @Test func mainLeaguesHaveABroadcaster() {
        let unknown = ["4429"]
        for league in SportsLeague.all where [.turkey, .europe, .big, .basketball].contains(league.group) && !unknown.contains(league.id) { #expect(Broadcaster.byLeague[league.id]?.isEmpty == false) }
    }
}
