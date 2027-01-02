import Foundation
import Observation
import StreamCore

/// Spor radarının takımları ve maçları. Son bilinen liste telefonda tutulur, sayfa beklemeden açılır.
@MainActor
@Observable
final class SportsModel {
    static let shared = SportsModel()
    static let teamsKey = "favoriTakimlar"
    static let leaguesKey = "sporLigleri"
    static let channelsKey = "macKanallari"
    static let standardLeagues = ["4339", "4480", "4328", "4546"]

    private struct Page: Codable {
        var date: Date
        var isWide: Bool
        var matches: [SportsMatch]
    }

    private(set) var teams: [SportsTeam]
    /// "Kaçırma" bölümünde maçı görünen ligler.
    private(set) var leagues: [String]
    private(set) var isLoading = false
    private(set) var hasFailed = false
    /// Lig numarası ya da "takim-" ile başlayan takım numarası.
    private var pages: [String: Page]
    /// Yaklaşan maçları hesaplardaki yayın akışında gösteren kanallar, maç numarasına göre.
    private(set) var channels: [String: [AppModel.MatchChannel]] = [:]
    /// Kullanıcının maça kendi eklediği kanallar, maç numarasına göre.
    private(set) var ownChannels: [String: [MediaItem]]
    /// Sayfanın üstünde seçilen spor dalı, `nil` hepsi demektir.
    var kind: SportsKind?
    /// Yayıncısına göre maçı verebilecek kanallar, lig numarasına göre.
    private(set) var likelyChannels: [String: [MediaItem]] = [:]
    /// Yayıncıların hesaplardaki ilk kanalı, yayıncının adıyla.
    private(set) var broadcasterChannels: [String: MediaItem] = [:]
    private(set) var isFindingChannels = false
    /// Kaynağın maça yazdığı kanallar, maç numarasına göre. Boş liste de sorulduğunu gösterir.
    private(set) var stations: [String: [MatchStation]] = [:]
    /// Maç merkezi anahtarı varsa süren maçların skoru ve dakikası.
    private(set) var live: [String: LiveScore] = [:]

    struct LiveScore: Equatable {
        let score: String
        let minute: Int?
    }
    /// Her maçın kanalına en son ne zaman bakıldığı.
    @ObservationIgnored private var channelChecks: [String: Date] = [:]
    @ObservationIgnored private var needsAnother = false
    @ObservationIgnored private let directory = SportsDirectory(http: URLSessionFetcher())

    private static let file = URL.cachesDirectory.appending(path: "maclar.json")

    static var savedTeams: [SportsTeam] {
        UserDefaults.standard.data(forKey: teamsKey).flatMap { try? JSONDecoder().decode([SportsTeam].self, from: $0) } ?? []
    }

    private init() {
        teams = Self.savedTeams
        leagues = UserDefaults.standard.stringArray(forKey: Self.leaguesKey) ?? Self.standardLeagues
        ownChannels = UserDefaults.standard.data(forKey: Self.channelsKey).flatMap { try? JSONDecoder().decode([String: [MediaItem]].self, from: $0) } ?? [:]
        pages = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Page].self, from: $0) } ?? [:]
    }

    /// Yedekten gelen seçimleri okur.
    func reload() {
        teams = Self.savedTeams
        leagues = UserDefaults.standard.stringArray(forKey: Self.leaguesKey) ?? Self.standardLeagues
        WidgetUpdates.shared.teamsChanged(teams)
    }

    // MARK: - Seçimler

    func isFavorite(_ team: SportsTeam) -> Bool { teams.contains { $0.id == team.id } }

    func toggle(_ team: SportsTeam) {
        if isFavorite(team) { teams.removeAll { $0.id == team.id } } else { teams.append(team) }
        UserDefaults.standard.set(try? JSONEncoder().encode(teams), forKey: Self.teamsKey)
        WidgetUpdates.shared.teamsChanged(teams)
        Task { await refresh() }
    }

    func setLeagues(_ ids: [String]) {
        leagues = SportsLeague.all.map(\.id).filter(ids.contains)
        UserDefaults.standard.set(leagues, forKey: Self.leaguesKey)
        Task { await refresh() }
    }

    /// Kanalı maça ekler, ekliyse çıkarır.
    func toggle(_ channel: MediaItem, for match: SportsMatch) {
        var list = ownChannels[match.id] ?? []
        if list.contains(where: { $0.id == channel.id }) { list.removeAll { $0.id == channel.id } } else { list.append(channel) }
        ownChannels[match.id] = list.isEmpty ? nil : list
        saveOwnChannels()
    }

    private func saveOwnChannels() {
        UserDefaults.standard.set(try? JSONEncoder().encode(ownChannels), forKey: Self.channelsKey)
    }

    // MARK: - Maçlar

    private var all: [SportsMatch] { SportsDirectory.unique(pages.values.flatMap(\.matches)) }

    private func isOfFavorite(_ match: SportsMatch) -> Bool { teams.contains { match.hasTeam($0.id) } }

    /// Favori takımların süren ve sıradaki maçları.
    var nextMatches: [SportsMatch] {
        all.filter { isOfFavorite($0) && [.waiting, .playing].contains($0.state()) }
    }

    private func isOfKind(_ match: SportsMatch) -> Bool { kind == nil || match.kind == kind }

    /// Favori takım yoksa seçili liglerin son sonuçları.
    var results: [SportsMatch] {
        let finished = all.filter { $0.state() == .finished && $0.score != nil }.reversed()
        let own = finished.filter(isOfFavorite)
        return Array((own.isEmpty ? finished.filter { leagues.contains($0.leagueID) } : own).prefix(12))
    }

    /// Seçili liglerin sıradaki maçları.
    var others: [SportsMatch] {
        all.filter { isOfKind($0) && leagues.contains($0.leagueID) && !isOfFavorite($0) && [.waiting, .playing].contains($0.state()) }
    }

    func matches(of team: SportsTeam) -> [SportsMatch] { all.filter { $0.hasTeam(team.id) } }
    func matches(in league: String) -> [SportsMatch] { all.filter { $0.leagueID == league } }

    /// Ligde o hafta oynayan takımlar.
    func teams(in league: String) -> [SportsTeam] {
        var known = Set<String>()
        return matches(in: league).flatMap { [$0.home, $0.away] }
            .filter { !$0.id.isEmpty && known.insert($0.id).inserted }
            .map { SportsTeam(id: $0.id, name: $0.name, badge: $0.badge, leagues: [league]) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Kanallar

    /// Yayın akışı birkaç günü geçmez, uzaktaki maçların kanalı aranmaz.
    static func isNear(_ match: SportsMatch) -> Bool {
        match.state() == .playing || (match.state() == .waiting && match.start.timeIntervalSinceNow < 2 * 24 * 60 * 60)
    }

    /// Seçili liglerin süren ve önümüzdeki 24 saatte başlayacak maçları.
    var today: [SportsMatch] { others.filter { $0.start.timeIntervalSinceNow < 24 * 60 * 60 } }
    var playing: [SportsMatch] { others.filter { $0.state() == .playing } }
    var upcoming: [SportsMatch] { others.filter { $0.state() == .waiting } }

    /// Ana sayfadaki maçlar Spor sayfasında seçilen spora bağlı değildir ve favori takımları da içerir.
    var homeToday: [SportsMatch] {
        all.filter { match in
            guard leagues.contains(match.leagueID) || isOfFavorite(match) else { return false }
            return match.state() == .playing || (match.state() == .waiting && Calendar.current.isDateInToday(match.start))
        }
    }

    /// Önce favori takımlar, sonra kanalı ya da yayıncısı bilinen maçlar, sonra liglerin seçilme sırası.
    var homePopular: [SportsMatch] {
        func rank(_ match: SportsMatch) -> Int {
            let league = leagues.firstIndex(of: match.leagueID) ?? leagues.count
            let isShown = !match.broadcasters.isEmpty || !certainChannels(for: match).isEmpty
            return (isOfFavorite(match) ? 0 : 10_000) + (isShown ? 0 : 1_000) + league
        }
        let ranked = homeToday.map { (match: $0, rank: rank($0)) }
        return ranked.sorted { ($0.rank, $0.match.start) < ($1.rank, $1.match.start) }.prefix(8).map { $0.match }
    }

    /// Favori takımların sıradaki maçları ve son sonuçları.
    var homeFavorites: (next: [SportsMatch], results: [SportsMatch]) {
        let finished = all.filter { isOfFavorite($0) && $0.state() == .finished && $0.score != nil }.reversed()
        return (Array(nextMatches.prefix(8)), Array(finished.prefix(8)))
    }

    /// Maç merkezinin "Bugün" bölümü: o günün bilinen bütün maçları.
    func matches(onDayOf date: Date) -> [SportsMatch] { all.filter { Calendar.current.isDate($0.start, inSameDayAs: date) } }

    func score(of match: SportsMatch) -> String? { live[match.id]?.score ?? match.score }

    /// Yayın akışında maçın adı geçen kanallar, başta kullanıcının ekledikleri.
    func certainChannels(for match: SportsMatch) -> [MediaItem] {
        let own = ownChannels[match.id] ?? []
        return own + (channels[match.id] ?? []).map(\.channel).filter { found in !own.contains { $0.id == found.id } }
    }

    /// Önce kaynağın adıyla yazdığı kanallar, sonra yayıncının öteki kanalları.
    func likelyChannels(for match: SportsMatch) -> [MediaItem] {
        let likely = likelyChannels[match.leagueID] ?? []
        let named = stations[match.id] ?? []
        guard !named.isEmpty else { return likely }
        let first = likely.filter { channel in named.contains { $0.matches(channel.name) } }
        let known = Set(first.map(\.id))
        return first + likely.filter { !known.contains($0.id) }
    }

    /// Yayıncının bu maç için bilinen kanalı, yoksa hesaplardaki ilk kanalı.
    func channel(of broadcaster: Broadcaster, for match: SportsMatch) -> (channel: MediaItem?, isExact: Bool) {
        let named = (stations[match.id] ?? []).filter { broadcaster.covers($0) }
        let exact = (likelyChannels[match.leagueID] ?? []).first { channel in named.contains { $0.matches(channel.name) } }
        if let exact { return (exact, true) }
        return (broadcasterChannels[broadcaster.name], !broadcaster.hasManyChannels)
    }

    func loadStations(of match: SportsMatch) async {
        guard stations[match.id] == nil, let found = try? await directory.stations(of: match.id) else { return }
        stations[match.id] = found
    }

    /// Süren maçların skoru. Günlük istek hakkı az olduğu için yalnızca sayfa açıkken, beş dakikada bir, en çok iki maça bakılır.
    func followScores() async {
        let key = UserDefaults.standard.string(forKey: MatchCenterModel.keyName) ?? ""
        guard !key.isEmpty else { return }
        while !Task.isCancelled {
            let matches = (nextMatches.filter { $0.state() == .playing } + playing).filter { $0.kind == .football && $0.hasSides }.prefix(2)
            for match in matches {
                let center = MatchCenterModel(match: match)
                await center.refresh(key: key)
                note(center.center, for: match)
            }
            try? await Task.sleep(for: .seconds(5 * 60))
        }
    }

    func note(_ center: MatchCenter?, for match: SportsMatch) {
        guard let center, let score = center.score else { return }
        live[match.id] = LiveScore(score: score, minute: center.isOver ? nil : center.minute)
    }

    /// Kanalları yarım saatte bir yeniden arar, akış maça az kala dolar.
    func findChannels(in model: AppModel, also match: SportsMatch? = nil) async {
        guard !isFindingChannels else { return }
        if likelyChannels.isEmpty || !model.isLoading(.live) {
            await model.loadIfNeeded(.live)
            let channels = model.sportChannels()
            likelyChannels = SportsLeague.likelyChannels(among: channels)
            broadcasterChannels = SportsLeague.firstChannels(among: channels)
        }
        let near = Array((nextMatches + (match.map { [$0] } ?? []) + others).filter(Self.isNear).prefix(40))
        let isDue = near.contains { (channelChecks[$0.id] ?? .distantPast).timeIntervalSinceNow < -30 * 60 }
        guard isDue, model.sources.contains(where: { $0.kind != .addon }) else { return }
        isFindingChannels = true
        defer { isFindingChannels = false }
        // Açık maçın olası kanallarının akışına da bakılır, yabancı kanallar ilk altmışın dışında kalabilir.
        let found = await model.channels(showing: near, also: match.map { Array(likelyChannels(for: $0).prefix(40)) } ?? [])
        guard !Task.isCancelled else { return }
        for match in near {
            channels[match.id] = found[match.id]
            // Listeler gelirken bakıldıysa sonuç eksiktir, yeniden bakılır.
            if !model.isLoading(.live) { channelChecks[match.id] = .now }
        }
        for match in near.prefix(12) where !Task.isCancelled { await loadStations(of: match) }
    }

    // MARK: - Yükleme

    /// Eskiyenleri yeniler. Maç sürerken daha sık bakılır, `isForced` hepsini yeniden ister.
    func refresh(isForced: Bool = false) async {
        // Yenileme sürerken takım eklenirse bitince bir kez daha bakılır.
        guard !isLoading else {
            needsAnother = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        repeat {
            needsAnother = false
            for team in teams { await load(team: team, isForced: isForced) }
            let own = teams.flatMap(\.leagues)
            var known = Set<String>()
            for league in own + leagues where known.insert(league).inserted {
                await load(league: league, isWide: own.contains(league), isForced: isForced)
            }
        } while needsAnother && !Task.isCancelled
        save()
    }

    func load(league: String, isWide: Bool = false, isForced: Bool = false) async {
        if !isForced, let page = pages[league], page.isWide || !isWide, !isStale(page) { return }
        do {
            let matches = try await directory.matches(in: league, isWide: isWide)
            pages[league] = Page(date: .now, isWide: isWide, matches: matches)
            hasFailed = false
        } catch {
            if !Task.isCancelled { hasFailed = true }
        }
    }

    private func load(team: SportsTeam, isForced: Bool) async {
        // Listeden seçilen takımın öteki kupaları ve rengi burada öğrenilir.
        if team.color == nil, let full = try? await directory.teams(named: team.name).first(where: { $0.id == team.id }),
            let index = teams.firstIndex(where: { $0.id == team.id }) {
            teams[index] = SportsTeam(id: full.id, name: full.name, badge: full.badge ?? team.badge, color: full.color ?? "", leagues: full.leagues)
            UserDefaults.standard.set(try? JSONEncoder().encode(teams), forKey: Self.teamsKey)
        }
        let key = "takim-\(team.id)"
        if !isForced, let page = pages[key], !isStale(page) { return }
        if let matches = try? await directory.nextAndLast(of: team.id) { pages[key] = Page(date: .now, isWide: false, matches: matches) }
    }

    private func isStale(_ page: Page) -> Bool {
        let isPlaying = page.matches.contains { $0.state() == .playing }
        return page.date.timeIntervalSinceNow < (isPlaying ? -5 : -45) * 60
    }

    private func save() {
        // Bir aydır bakılmayan ligler tutulmaz.
        pages = pages.filter { $0.value.date.timeIntervalSinceNow > -30 * 24 * 60 * 60 }
        // Biten maçın eklenen kanalı bir daha gerekmez.
        let finished = Set(pages.values.flatMap(\.matches).filter { $0.state() == .finished }.map(\.id))
        if ownChannels.keys.contains(where: finished.contains) {
            ownChannels = ownChannels.filter { !finished.contains($0.key) }
            saveOwnChannels()
        }
        try? JSONEncoder().encode(pages).write(to: Self.file, options: .atomic)
    }
}

extension AppModel {
    struct MatchChannel: Identifiable {
        var id: String { channel.id }
        let channel: MediaItem
        let programme: Programme
    }

    func liveChannels(in group: LiveGroup) -> [MediaItem] {
        catalog(of: .live)?.channels(in: group) ?? []
    }

    /// Spor ve ulusal kanallar, aynı ad bir kez.
    func sportChannels() -> [MediaItem] {
        var seen = Set<String>()
        return (liveChannels(in: .sport) + liveChannels(in: .national)).filter { seen.insert($0.name.searchKey).inserted }
    }

    /// Maçları yayın akışında gösteren kanallar: spor kanalları, favoriler ve ulusal kanallar.
    func channels(showing matches: [SportsMatch], also extra: [MediaItem] = []) async -> [String: [MatchChannel]] {
        await loadIfNeeded(.live)
        var seen = Set<String>()
        let candidates = (extra + Array(liveChannels(in: .sport).prefix(60)) + favorites.filter { $0.kind == .live } + liveChannels(in: .national))
            .filter { seen.insert($0.name.searchKey).inserted }.prefix(110 + extra.count)
        var found: [String: [MatchChannel]] = [:]
        // Sunucuyu yormamak için aynı anda dört kanala sorulur.
        for start in stride(from: 0, to: candidates.count, by: 4) {
            let tasks = candidates[start..<min(start + 4, candidates.count)].map { channel in
                Task { (channel, await programmes(for: channel)) }
            }
            for task in tasks {
                let (channel, programmes) = await task.value
                for match in matches {
                    guard let programme = programmes.first(where: match.isShown) else { continue }
                    found[match.id, default: []].append(MatchChannel(channel: channel, programme: programme))
                }
            }
            guard !Task.isCancelled else { return found }
        }
        return found
    }
}
