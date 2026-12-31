import Foundation

/// Bir ligin Türkiye'deki yayıncısı ve kanallarının hesaplarda yazıldığı biçimler.
public struct Broadcaster: Hashable, Sendable {
    public let name: String
    let spellings: [[String]]

    init(_ name: String, _ spellings: String...) {
        self.name = name
        self.spellings = spellings.map { $0.split(separator: " ").map(String.init) }
    }

    /// "TR: beIN Sports 1 HD" gibi adlarda yayıncının sözcükleri yan yana geçer.
    func matches(words: [String]) -> Bool {
        guard !words.contains("haber") else { return false }
        return spellings.contains { spelling in
            words.indices.contains { words[$0...].starts(with: spelling) }
        }
    }

    static func words(of name: String) -> [String] {
        name.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static let bein = Broadcaster("beIN Sports", "bein sports", "bein sport", "beinsports", "beinsport")
    static let sSport = Broadcaster("S Sport", "s sport", "s sports", "ssport")
    static let trt = [
        Broadcaster("TRT 1", "trt 1", "trt1"), Broadcaster("TRT Spor", "trt spor", "trtspor"), Broadcaster("tabii spor", "tabii spor", "tabii"),
    ]
    static let atv = [Broadcaster("ATV", "atv"), Broadcaster("A Spor", "a spor", "aspor")]

    /// 2026-2027 sezonunun yayıncıları.
    static let byLeague: [String: [Broadcaster]] = [
        "4339": [bein], "4676": [bein], "4328": [bein], "4334": [bein], "4475": [bein],
        "4335": [sSport], "4331": [sSport], "4332": [sSport], "4546": [sSport], "4387": [sSport],
        "4480": trt, "4481": trt, "5071": trt, "4960": atv,
    ]
}

extension SportsMatch {
    public var broadcasters: [Broadcaster] { Broadcaster.byLeague[leagueID] ?? [] }
}

extension SportsLeague {
    /// Her ligin yayıncısına ait kanallar. Hesaptaki yazılış sırası korunur.
    public static func likelyChannels(among channels: [MediaItem]) -> [String: [MediaItem]] {
        let named = channels.map { (channel: $0, words: Broadcaster.words(of: $0.name)) }
        return Broadcaster.byLeague.mapValues { broadcasters in
            broadcasters.flatMap { broadcaster in named.filter { broadcaster.matches(words: $0.words) }.map(\.channel) }
        }
    }
}
