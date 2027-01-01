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

    /// Kaynağın yazdığı kanal bu yayıncının mı.
    public func covers(_ station: MatchStation) -> Bool { matches(words: Self.words(of: station.name)) }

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

extension Broadcaster {
    private static func own(_ name: String, _ spellings: String...) -> Broadcaster {
        Broadcaster(name, spellings: spellings.isEmpty ? [name] : spellings, hasManyChannels: true)
    }

    private init(_ name: String, spellings: [String], hasManyChannels: Bool) {
        self.name = name
        self.hasManyChannels = hasManyChannels
        self.spellings = spellings.map { $0.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    }

    /// Maçı yurt dışında verebilecek kanallar. Hesaplardaki yabancı kanallar bunlarla bulunur, Türkiye'dekilerden sonra gelir.
    static let abroad: [String: [Broadcaster]] = [
        "4328": [
            own("Sky Sports Premier League", "sky sports premier league", "sky sport premier league"), own("Sky Sports Main Event"), own("TNT Sports"),
            own("Diema Sport"), own("GO3 Extra Sport", "go3 extra sport", "go3 extra"), own("İdman TV", "idman tv", "idman"), own("Setanta Sports"),
            own("Arena Sport", "arena sport", "arena premium"), own("Nova Sports Premier League", "nova sports premier league", "novasports premier league"),
            own("V Sport Premier League"), own("Viaplay"), own("SuperSport"), own("Match 4"), own("TV3 MAX"), own("Canal+ Foot", "canal foot"),
        ],
        "4335": [own("LaLiga TV", "laliga tv", "m laliga", "movistar laliga", "dazn laliga", "la liga")],
        "4331": [own("Sky Sport Bundesliga", "sky sport bundesliga", "sky bundesliga", "sky de bundesliga")],
        "4332": [own("DAZN", "dazn serie a", "dazn 1 italia", "dazn 1 it", "zona dazn"), own("Sky Sport Calcio")],
        "4334": [own("Ligue 1+", "ligue 1")],
        "4480": [own("TNT Sports"), own("Movistar Liga de Campeones", "liga de campeones"), own("Canal+ Foot", "canal foot"), own("Sky Sport Uno")],
        "4481": [own("TNT Sports"), own("Movistar Liga de Campeones", "liga de campeones"), own("Canal+ Foot", "canal foot")],
        "4387": [own("NBA TV"), own("ESPN")],
        "4370": [own("Sky Sports F1", "sky sports f1", "sky sport f1"), own("DAZN F1")],
        "4407": [own("Sky Sport MotoGP"), own("DAZN MotoGP"), own("TNT Sports")],
        "4464": [own("Sky Sports Tennis", "sky sports tennis", "sky sport tennis"), own("Tennis Channel"), own("Eurosport")],
        "4517": [own("Sky Sports Tennis", "sky sports tennis", "sky sport tennis"), own("Tennis Channel"), own("Eurosport")],
    ]
}

extension SportsMatch {
    public var broadcasters: [Broadcaster] { Broadcaster.byLeague[leagueID] ?? [] }
    public var foreignBroadcasters: [Broadcaster] { Broadcaster.abroad[leagueID] ?? [] }
}

/// Maç kaynağının bu maç için yazdığı kanal: "BeIn Sports 1 Turkey".
public struct MatchStation: Hashable, Sendable {
    public let name: String
    public let country: String

    public init(name: String, country: String) {
        self.name = name
        self.country = country
    }

    private static let extras: Set<String> = [
        "hd", "uhd", "fhd", "4k", "tv", "turkey", "turkiye", "us", "usa", "uk", "nz", "au", "aus", "italia", "italy", "espana", "spain", "france", "germany",
    ]

    /// Hesaptaki kanal bu mu. Sayılar da tutmalıdır: "beIN Sports 1", "beIN Sports 10" değildir.
    public func matches(_ channel: String) -> Bool {
        let all = Broadcaster.words(of: name)
        var wanted = all.filter { !Self.extras.contains($0) }
        // "NBA TV" yalnızca "nba" kalmasın.
        if wanted.count == 1, all.count == 2, all.last == "tv" { wanted = all }
        let words = Broadcaster.words(of: channel)
        guard !wanted.isEmpty, wanted.count > 1 || wanted[0].count > 3 else { return false }
        guard let start = words.indices.first(where: { words[$0...].starts(with: wanted) }) else { return false }
        // Adda sayı yoksa hesaptaki numaralı kanal başka bir kanaldır.
        guard let next = words[(start + wanted.count)...].first, wanted.allSatisfy({ Int($0) == nil }) else { return true }
        return Int(next) == nil
    }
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
        var result: [String: [MediaItem]] = [:]
        for league in Set(Broadcaster.byLeague.keys).union(Broadcaster.abroad.keys) {
            var seen = Set<String>()
            let broadcasters = (Broadcaster.byLeague[league] ?? []) + (Broadcaster.abroad[league] ?? [])
            result[league] = broadcasters.flatMap { broadcaster in named.filter { broadcaster.matches(words: $0.words) }.map(\.channel) }
                .filter { seen.insert($0.id).inserted }
        }
        return result
    }
}
