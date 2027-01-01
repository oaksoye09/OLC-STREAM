import Foundation

/// Bir ligin Türkiye'deki yayıncısı ve kanallarının hesaplarda yazıldığı biçimler.
public struct Broadcaster: Hashable, Sendable {
    public let name: String
    /// Aynı adla numaralı birkaç kanalı var. Maçın hangisinde olduğu adından bilinmez.
    public let hasManyChannels: Bool
    let spellings: [[String]]

    init(_ name: String, _ spellings: String..., hasManyChannels: Bool = false) {
        self.name = name
        self.hasManyChannels = hasManyChannels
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

    static let bein = Broadcaster("beIN Sports", "bein sports", "bein sport", "beinsports", "beinsport", hasManyChannels: true)
    static let sSport = Broadcaster("S Sport", "s sport", "s sports", "ssport", hasManyChannels: true)
    static let htSpor = Broadcaster("HT Spor", "ht spor", "htspor")
    static let sporSmart = Broadcaster("Spor Smart", "spor smart", "sport smart", "sports smart", "smart spor", hasManyChannels: true)
    static let trt = [
        Broadcaster("TRT 1", "trt 1", "trt1"), Broadcaster("TRT Spor", "trt spor", "trtspor"), Broadcaster("tabii spor", "tabii spor", "tabii", hasManyChannels: true),
    ]
    static let atv = [Broadcaster("ATV", "atv"), Broadcaster("A Spor", "a spor", "aspor")]

    /// 2026-2027 sezonunun yayıncıları.
    static let byLeague: [String: [Broadcaster]] = [
        "4339": [bein], "4676": [bein], "4328": [bein], "4334": [bein], "4475": [bein],
        "4335": [sSport], "4331": [sSport], "4332": [sSport], "4546": [sSport], "4387": [sSport],
        "4480": trt, "4481": trt, "5071": trt, "4960": atv,
        // Uluslar Ligi, İngiltere ve İspanya kupaları
        "4490": atv, "4482": [trt[1], trt[2]], "4483": [htSpor],
        // Hollanda, Portekiz, İskoçya, Suudi Arabistan, Brezilya, Arjantin
        "4337": [sSport, htSpor], "4344": [bein], "4330": [sSport], "4668": [sSport, htSpor], "4351": [sporSmart], "4406": [sporSmart],
        // Formula 1, MotoGP, ATP, WTA
        "4370": [bein], "4407": [sSport], "4464": [sSport], "4517": [bein],
    ]
}

extension SportsMatch {
    public var broadcasters: [Broadcaster] { Broadcaster.byLeague[leagueID] ?? [] }
}

extension SportsLeague {
    /// Her yayıncının hesaplardaki ilk kanalı, yayıncının adıyla.
    public static func firstChannels(among channels: [MediaItem]) -> [String: MediaItem] {
        let named = channels.map { (channel: $0, words: Broadcaster.words(of: $0.name)) }
        var result: [String: MediaItem] = [:]
        for broadcaster in Set(Broadcaster.byLeague.values.joined()) {
            result[broadcaster.name] = named.first { broadcaster.matches(words: $0.words) }?.channel
        }
        return result
    }

    /// Her ligin yayıncısına ait kanallar. Hesaptaki yazılış sırası korunur.
    public static func likelyChannels(among channels: [MediaItem]) -> [String: [MediaItem]] {
        let named = channels.map { (channel: $0, words: Broadcaster.words(of: $0.name)) }
        return Broadcaster.byLeague.mapValues { broadcasters in
            broadcasters.flatMap { broadcaster in named.filter { broadcaster.matches(words: $0.words) }.map(\.channel) }
        }
    }
}
