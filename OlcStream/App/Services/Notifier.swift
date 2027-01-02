import BackgroundTasks
import Foundation
import Observation
import StreamCore
import UserNotifications

/// Telefonun kendi ürettiği bildirimler. Sunucu yoktur, yeni içerik listeler yenilendikçe fark edilir.
@MainActor
@Observable
final class Notifier {
    static let refreshTask = "com.olcayaksoy01.OlcStream.yenile"
    static let enabledKey = "bildirimler"
    static let genresKey = "bildirimTurleri"
    static let wishesKey = "beklenenler"
    static let episodesKey = "bolumBildirimi"
    static let filmsKey = "filmBildirimi"
    static let rainKey = "yagmurBildirimi"
    private static let rainPrefix = "yagmur-"
    static let rainLeadKey = "yagmurKacDakikaOnce"
    private static let rainAlertsKey = "yagmurBildirimSaatleri"
    private static let datesKey = "sonGorulenIcerik"
    private static let episodeCheckKey = "sonBolumBakisi"
    private static let episodePrefix = "bolum-"
    private static let programmePrefix = "program-"
    static let followedKey = "takipEdilenler"
    private static let followPrefix = "takip-"

    private(set) var isEnabled: Bool
    /// iOS izni kapalıysa yalnızca telefonun ayarlarından açılabilir.
    private(set) var isDenied = false
    private(set) var genres: Set<Genre>
    /// Hesaplara gelince haber verilecek film ve diziler.
    private(set) var wishes: [TitleInfo]
    var announcesEpisodes: Bool {
        didSet {
            defaults.set(announcesEpisodes, forKey: Self.episodesKey)
            defaults.removeObject(forKey: Self.episodeCheckKey)
        }
    }
    /// Türü ne olursa olsun hesaplara eklenen filmler.
    var announcesFilms: Bool {
        didSet { defaults.set(announcesFilms, forKey: Self.filmsKey) }
    }
    /// Yağmur veya kar başlamadan önce.
    var announcesRain: Bool {
        didSet {
            defaults.set(announcesRain, forKey: Self.rainKey)
            Task { await scheduleRain() }
        }
    }
    static let warningsKey = "havaUyarilari"
    static let warningLeadKey = "havaUyarisiKacDakikaOnce"
    private static let warningPrefix = "hava-uyari-"
    private static let warningDatesKey = "havaUyariSaatleri"
    /// Fırtına, don ve sis gibi uyarılar.
    var announcesWarnings: Bool {
        didSet {
            defaults.set(announcesWarnings, forKey: Self.warningsKey)
            Task { await scheduleWarnings() }
        }
    }
    /// Yağmurdan ne kadar önce haber verileceği.
    enum RainLead: String, CaseIterable, Identifiable {
        case quarterHour, halfHour, hour, twoHours, threeHours, sixHours

        var id: Self { self }
        var minutes: Double {
            switch self {
            case .quarterHour: 15
            case .halfHour: 30
            case .hour: 60
            case .twoHours: 120
            case .threeHours: 180
            case .sixHours: 360
            }
        }
        var title: String { minutes < 60 ? tr("\(Int(minutes)) dakika önce") : tr("\(Int(minutes / 60)) saat önce") }
    }

    var rainLead: RainLead {
        didSet {
            defaults.set(rainLead.rawValue, forKey: Self.rainLeadKey)
            Task { await scheduleRain() }
        }
    }
    private static var savedRainLead: RainLead {
        UserDefaults.standard.string(forKey: rainLeadKey).flatMap(RainLead.init) ?? .hour
    }
    /// Şiddetli havadan ne kadar önce haber verileceği.
    var warningLead: RainLead {
        didSet {
            defaults.set(warningLead.rawValue, forKey: Self.warningLeadKey)
            Task { await scheduleWarnings() }
        }
    }
    private static var savedWarningLead: RainLead {
        UserDefaults.standard.string(forKey: warningLeadKey).flatMap(RainLead.init) ?? .hour
    }
    static let matchesKey = "macHatirlatmasi"
    static let matchLeadKey = "macKacDakikaOnce"
    private static let matchPrefix = "mac-"
    private static let matchRemindersKey = "hatirlatilacakMaclar"
    /// Tek tek "Hatırlat" denen maçlar, favori takımın olması gerekmez.
    private(set) var remindedMatches: [SportsMatch] = UserDefaults.standard.data(forKey: matchRemindersKey)
        .flatMap { try? JSONDecoder().decode([SportsMatch].self, from: $0) } ?? []

    func toggleReminder(_ match: SportsMatch) async {
        if remindedMatches.contains(where: { $0.id == match.id }) {
            remindedMatches.removeAll { $0.id == match.id }
        } else {
            if !isEnabled { await setEnabled(true) }
            guard isEnabled else { return }
            remindedMatches.append(match)
        }
        remindedMatches.removeAll { $0.start < .now }
        defaults.set(try? JSONEncoder().encode(remindedMatches), forKey: Self.matchRemindersKey)
        await scheduleMatches()
    }

    /// Maçtan önce bildirim gelecek mi: tek tek seçildi ya da favori takımın maçı.
    func reminds(_ match: SportsMatch) -> Bool {
        guard isEnabled else { return false }
        return remindedMatches.contains { $0.id == match.id } || (announcesMatches && SportsModel.shared.nextMatches.contains { $0.id == match.id })
    }
    /// Favori takımların maçları. Kapalı gelir.
    var announcesMatches: Bool {
        didSet {
            defaults.set(announcesMatches, forKey: Self.matchesKey)
            Task { await scheduleMatches() }
        }
    }
    var matchLead: RainLead {
        didSet {
            defaults.set(matchLead.rawValue, forKey: Self.matchLeadKey)
            Task { await scheduleMatches() }
        }
    }
    private static var savedMatchLead: RainLead {
        UserDefaults.standard.string(forKey: matchLeadKey).flatMap(RainLead.init) ?? .hour
    }
    /// Takip edilen bir programın yaklaşan yayını.
    struct Match: Identifiable {
        var id: String { "\(channel.id)-\(Int(programme.start.timeIntervalSince1970))" }
        let programme: Programme
        let channel: MediaItem
    }

    /// Yayın akışında aranacak program adları.
    private(set) var followed: [String]
    private(set) var upcoming: [Match] = []
    private(set) var isScanning = false
    @ObservationIgnored private var lastScan = Date.distantPast
    /// Hatırlatması kurulan programlar.
    private(set) var reminders: Set<String> = []

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var center: UNUserNotificationCenter { .current() }
    @ObservationIgnored private var isChecking = false
    /// Başlamasına az kala haber verilenler, yeniden bakınca yinelenmez.
    @ObservationIgnored private var announced: Set<String> = []

    init() {
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        announcesEpisodes = defaults.object(forKey: Self.episodesKey) as? Bool ?? true
        announcesFilms = defaults.object(forKey: Self.filmsKey) as? Bool ?? true
        announcesRain = defaults.object(forKey: Self.rainKey) as? Bool ?? true
        rainLead = Self.savedRainLead
        // Şiddetli hava uyarıları kapalı gelir, isteyen açar.
        announcesWarnings = defaults.bool(forKey: Self.warningsKey)
        warningLead = Self.savedWarningLead
        announcesMatches = defaults.bool(forKey: Self.matchesKey)
        matchLead = Self.savedMatchLead
        genres = Self.savedGenres
        wishes = Self.savedWishes
        followed = defaults.stringArray(forKey: Self.followedKey) ?? []
    }

    private static var savedGenres: Set<Genre> {
        Set((UserDefaults.standard.stringArray(forKey: genresKey) ?? []).compactMap(Genre.init))
    }

    private static var savedWishes: [TitleInfo] {
        UserDefaults.standard.data(forKey: wishesKey)
            .flatMap { try? JSONDecoder().decode([TitleInfo].self, from: $0) } ?? []
    }

    // MARK: - Ayarlar

    /// Açılırken iOS iznini ister. İzin verilmezse kapalı kalır.
    /// Maç hatırlatmasını açar. Bildirimler kapalıysa önce izin ister.
    func remindMatches(_ isOn: Bool) async {
        if isOn, !isEnabled { await setEnabled(true) }
        announcesMatches = isOn && isEnabled
    }

    func setEnabled(_ isOn: Bool) async {
        if isOn, !(await allow()) { return }
        isEnabled = isOn
        defaults.set(isOn, forKey: Self.enabledKey)
        if !isOn {
            center.removeAllPendingNotificationRequests()
            reminders = []
            defaults.removeObject(forKey: Self.episodeCheckKey)
        }
    }

    private func allow() async -> Bool {
        let isAllowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        isDenied = !isAllowed
        return isAllowed
    }

    func setGenre(_ genre: Genre, isOn: Bool) {
        if isOn { genres.insert(genre) } else { genres.remove(genre) }
        defaults.set(genres.map(\.rawValue), forKey: Self.genresKey)
    }

    func isWaiting(for title: TitleInfo) -> Bool {
        wishes.contains { $0.id == title.id }
    }

    func toggleWish(_ title: TitleInfo) async {
        if isWaiting(for: title) {
            wishes.removeAll { $0.id == title.id }
        } else {
            if !isEnabled { await setEnabled(true) }
            guard isEnabled else { return }
            wishes.append(title)
        }
        saveWishes()
    }

    private func saveWishes() {
        defaults.set(try? JSONEncoder().encode(wishes), forKey: Self.wishesKey)
    }

    /// Yedekten gelen ayarları okur. İzin bu telefonda henüz verilmediyse sorulur.
    func reload() async {
        SportsModel.shared.reload()
        genres = Self.savedGenres
        wishes = Self.savedWishes
        followed = defaults.stringArray(forKey: Self.followedKey) ?? []
        announcesEpisodes = defaults.object(forKey: Self.episodesKey) as? Bool ?? true
        announcesFilms = defaults.object(forKey: Self.filmsKey) as? Bool ?? true
        announcesRain = defaults.object(forKey: Self.rainKey) as? Bool ?? true
        rainLead = Self.savedRainLead
        // Şiddetli hava uyarıları kapalı gelir, isteyen açar.
        announcesWarnings = defaults.bool(forKey: Self.warningsKey)
        warningLead = Self.savedWarningLead
        announcesMatches = defaults.bool(forKey: Self.matchesKey)
        matchLead = Self.savedMatchLead
        await setEnabled(defaults.bool(forKey: Self.enabledKey))
        if isDenied {
            isEnabled = false
            defaults.set(false, forKey: Self.enabledKey)
        }
    }

    // MARK: - Program hatırlatma

    private static func programmeID(_ programme: Programme, _ channel: MediaItem) -> String {
        "\(programmePrefix)\(channel.id)-\(Int(programme.start.timeIntervalSince1970))"
    }

    func hasReminder(_ programme: Programme, on channel: MediaItem) -> Bool {
        reminders.contains(Self.programmeID(programme, channel))
    }

    func loadReminders() async {
        reminders = Set(
            await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.programmePrefix) })
    }

    struct UpcomingReminder: Identifiable, Sendable {
        let id: String
        let title: String
        let channel: MediaItem
        let start: Date
    }

    /// Kurulan program hatırlatmaları, yakın olan önce.
    func upcomingReminders() async -> [UpcomingReminder] {
        let requests = await center.pendingNotificationRequests()
        return requests.compactMap { request -> UpcomingReminder? in
            guard request.identifier.hasPrefix(Self.programmePrefix), let item = AppLinks.item(in: request.content.userInfo),
                let start = request.identifier.split(separator: "-").last.flatMap({ Double($0) })
            else { return nil }
            return UpcomingReminder(
                id: request.identifier, title: request.content.title, channel: item, start: Date(timeIntervalSince1970: start))
        }
        .sorted { $0.start < $1.start }
    }

    func removeReminder(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        reminders.remove(id)
    }

    func toggleReminder(_ programme: Programme, on channel: MediaItem) async {
        let id = Self.programmeID(programme, channel)
        if reminders.remove(id) != nil {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            return
        }
        if !isEnabled { await setEnabled(true) }
        guard isEnabled, programme.start > .now else { return }
        // İki dakika önce haber verir, program daha yakınsa hemen.
        let delay = max(1, programme.start.timeIntervalSinceNow - 120)
        await send(
            id: id, title: programme.title, body: tr("\(channel.name) kanalında başlıyor."), item: channel,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        reminders.insert(id)
    }

    // MARK: - Takip edilen programlar

    static let clubs = ["gs": "Galatasaray", "fb": "Fenerbahçe", "bjk": "Beşiktaş", "ts": "Trabzonspor"]

    func follow(_ name: String) async {
        let typed = name.trimmingCharacters(in: .whitespaces)
        // Takımların kısa adları yayın akışında geçmez.
        let name = Self.clubs[typed.searchKey] ?? typed
        guard name.count >= 3, !followed.contains(where: { $0.searchKey == name.searchKey }) else { return }
        if !isEnabled { await setEnabled(true) }
        followed.append(name)
        defaults.set(followed, forKey: Self.followedKey)
    }

    func unfollow(_ name: String) {
        followed.removeAll { $0 == name }
        defaults.set(followed, forKey: Self.followedKey)
    }

    /// Takip edilenleri yayın akışında arar, bulunanların bildirimini yeniden kurar.
    func scanProgrammes(_ model: AppModel) async {
        let keys = followed.map(\.searchKey)
        if keys.isEmpty { upcoming = [] }
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        var found: [Match] = []
        if !keys.isEmpty {
            func list(of group: LiveGroup) -> [MediaItem] {
                model.catalog(of: .live)?.channels(in: group) ?? []
            }
            // Maçlar çoğunlukla spor kanallarındadır.
            let (sport, national) = (list(of: .sport), list(of: .national))
            var seen = Set<String>()
            let channels = (model.favorites.filter { $0.kind == .live } + model.recents + Array(sport.prefix(40)) + national)
                .filter { seen.insert($0.name.searchKey).inserted }.prefix(90)
            // Sunucuyu yormamak için aynı anda dört kanala sorulur.
            for start in stride(from: 0, to: channels.count, by: 4) {
                let tasks = channels[start..<min(start + 4, channels.count)].map { channel in
                    Task { (channel, await model.programmes(for: channel)) }
                }
                for task in tasks {
                    let (channel, programmes) = await task.value
                    for programme in programmes where programme.end > .now {
                        let title = programme.title.searchKey
                        if keys.contains(where: title.contains) { found.append(Match(programme: programme, channel: channel)) }
                    }
                }
                guard !Task.isCancelled else { return }
            }
            lastScan = .now
        }
        found.sort { $0.programme.start < $1.programme.start }
        upcoming = Array(found.filter { $0.programme.start > .now }.prefix(12))
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.followPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard isEnabled else { return }
        for match in upcoming {
            // Beş dakikadan az kaldıysa hemen haber verir.
            let delay = max(1, match.programme.start.timeIntervalSinceNow - 5 * 60)
            guard delay > 1 || announced.insert(match.id).inserted else { continue }
            await send(
                id: Self.followPrefix + match.id, title: match.programme.title,
                body: "\(match.channel.name), \(match.programme.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))",
                item: match.channel, trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        }
    }

    // MARK: - Yeni içerik

    /// Listeler yenilendikten sonra çağrılır.
    func check(_ model: AppModel) async {
        guard isEnabled, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        await scheduleRain()
        await scheduleWarnings()
        if announcesMatches {
            await SportsModel.shared.refresh()
            await SportsModel.shared.findChannels(in: model)
        }
        await scheduleMatches()
        for kind in [MediaKind.movie, .series] {
            guard let catalog = model.catalog(of: kind) else { continue }
            await announce(catalog, kind: kind)
        }
        await scheduleEpisodes(model)
        if lastScan.timeIntervalSinceNow < -30 * 60 { await scanProgrammes(model) }
    }

    private func announce(_ catalog: Catalog, kind: MediaKind) async {
        let key = "\(Self.datesKey).\(kind.rawValue)"
        let last = defaults.object(forKey: key) as? Int
        let (wishes, genres) = (wishes.filter { $0.kind == kind }, genres)
        let new = await Self.newContent(in: catalog, wishes: wishes, genres: genres, after: last)
        for arrival in new.arrivals {
            await send(
                id: "geldi-\(arrival.title.id)", title: tr("\(arrival.title.name) geldi"),
                body: tr("Beklediğin \(kind == .movie ? tr("film") : tr("dizi")) artık hesabında. Açmak için dokun."),
                item: arrival.item)
        }
        if !new.arrivals.isEmpty {
            let arrived = Set(new.arrivals.map(\.title.id))
            self.wishes.removeAll { arrived.contains($0.id) }
            saveWishes()
        }
        if kind == .movie, announcesFilms {
            // Tek bildirimde toplanır, sevilen türler başta yazar. Tür bildirimleri ayrıca gelmez.
            if let last { await announceFilms(in: catalog, after: last, favorites: new.additions.flatMap(\.items)) }
            if new.newestDate > 0 { defaults.set(new.newestDate, forKey: key) }
            return
        }
        for addition in new.additions {
            let names = addition.items.prefix(3).map(\.name).joined(separator: ", ")
            await send(
                id: "yeni-\(kind.rawValue)-\(addition.genre.rawValue)",
                title: tr("\(addition.genre.shownValue): \(addition.items.count) yeni \(kind == .movie ? tr("film") : tr("dizi"))"),
                body: names, item: addition.items[0])
        }
        if new.newestDate > 0 { defaults.set(new.newestDate, forKey: key) }
    }

    private func announceFilms(in catalog: Catalog, after date: Int, favorites: [MediaItem]) async {
        let films = await Self.added(to: catalog, after: date)
        guard !films.isEmpty else { return }
        let liked = Set(favorites.map(\.id))
        let ordered = films.filter { liked.contains($0.id) } + films.filter { !liked.contains($0.id) }
        await send(
            id: "yeni-filmler", title: films.count == 1 ? tr("Yeni film eklendi") : tr("\(films.count) yeni film eklendi"),
            body: ordered.prefix(3).map(\.name).joined(separator: ", "), item: ordered[0])
    }

    @concurrent
    private nonisolated static func added(to catalog: Catalog, after date: Int) async -> [MediaItem] {
        catalog.added(after: date)
    }

    /// Takip edilen dizilerin iki haftalık yeni bölümleri, günde bir kez kurulur.
    private func scheduleEpisodes(_ model: AppModel) async {
        if let last = defaults.object(forKey: Self.episodeCheckKey) as? Date, last.timeIntervalSinceNow > -24 * 60 * 60 {
            return
        }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.episodePrefix) }
        guard announcesEpisodes else {
            center.removePendingNotificationRequests(withIdentifiers: old)
            return
        }
        var planned: [(date: DateComponents, id: String, text: String, series: MediaItem)] = []
        let calendar = Calendar.current
        for series in model.followedSeries.prefix(30) {
            guard let info = await model.info(for: series),
                let episodes = try? await model.titles.guide.episodeDates(of: info.id)
            else { continue }
            guard !Task.isCancelled else { return }
            for episode in episodes {
                let parts = episode.day.split(separator: "-").compactMap { Int($0) }
                guard parts.count == 3 else { continue }
                // Yayın saati bilinmediği için o gün öğlen haber verilir.
                let date = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
                guard let day = calendar.date(from: date), day > .now, day.timeIntervalSinceNow < 14 * 24 * 60 * 60
                else { continue }
                let mark = WatchProgress.EpisodeMark(season: episode.season, number: episode.number).text
                planned.append((date, "\(Self.episodePrefix)\(info.id)-\(mark)", mark, series))
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // iOS uygulama başına en çok 64 bekleyen bildirim tutar.
        for episode in planned.prefix(40) {
            await send(
                id: episode.id, title: episode.series.name, body: tr("Yeni bölüm bugün yayınlanıyor: \(episode.text)"),
                item: episode.series,
                trigger: UNCalendarNotificationTrigger(dateMatching: episode.date, repeats: false))
        }
        defaults.set(Date.now, forKey: Self.episodeCheckKey)
    }

    // MARK: - Yağmur

    /// Sonraki bir günün yağışlarını önceden kurar, böylece uygulama kapalıyken de haber gelir. Tahmin değişince yeniden kurulur.
    func scheduleRain() async {
        guard isEnabled, announcesRain else { return await removeRain() }
        guard let spot = WeatherModel.lastSpot,
            let forecast = try? await RainForecast.load(
                latitude: spot.latitude, longitude: spot.longitude, http: URLSessionFetcher())
        else { return }
        await removeRain()
        guard isEnabled, announcesRain else { return }
        let now = Date.now
        let lead = rainLead.minutes * 60
        // Son saatlerde haber verildiyse az kalan yağmur için yeniden uyarmaz.
        var alerts = (defaults.array(forKey: Self.rainAlertsKey) as? [Date] ?? []).filter { $0 <= now && $0 > now.addingTimeInterval(-lead - 3 * 60 * 60) }
        let wasAlerted = !alerts.isEmpty
        for spell in forecast.spells {
            var dates = [spell.start.addingTimeInterval(-lead)].filter { $0 > now }
            if dates.isEmpty, !wasAlerted { dates = [now.addingTimeInterval(1)] }
            for date in dates {
                let content = UNMutableNotificationContent()
                content.title = spell.isSnow ? tr("Kar yaklaşıyor") : tr("Yağmur yaklaşıyor")
                content.body = tr("Saat \(spell.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))) civarında \(spell.isSnow ? tr("kar") : tr("yağmur")) bekleniyor. Olasılık %\(spell.chance).")
                // Gece uyandırmaz, sessizce görünür.
                content.sound = (7..<23).contains(Calendar.current.component(.hour, from: date)) ? .default : nil
                try? await center.add(
                    UNNotificationRequest(
                        identifier: "\(Self.rainPrefix)\(Int(date.timeIntervalSince1970))", content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)))
                alerts.append(date)
            }
        }
        defaults.set(alerts, forKey: Self.rainAlertsKey)
    }

    /// Fırtına, dolu, sis: seçilen süre kadar önce. Aynı uyarı bir buçuk gün yinelenmez.
    func scheduleWarnings() async {
        let isOn = isEnabled && announcesWarnings
        var warnings: [WeatherDetails.Warning] = []
        if isOn {
            guard let spot = WeatherModel.lastSpot,
                let details = try? await WeatherModel.loadDetails(
                    latitude: spot.latitude, longitude: spot.longitude, http: URLSessionFetcher())
            else { return }
            warnings = details.warnings
        }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.warningPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let now = Date.now
        // Henüz çıkmamış bildirimin saati ileridedir, o yeniden kurulur.
        var sent = (defaults.dictionary(forKey: Self.warningDatesKey) as? [String: Date] ?? [:])
            .filter { $0.value <= now && $0.value > now.addingTimeInterval(-36 * 60 * 60) }
        for warning in warnings where sent[warning.kind.rawValue] == nil {
            let date = max(now.addingTimeInterval(1), warning.start.addingTimeInterval(-warningLead.minutes * 60))
            let time = warning.start > now ? tr("Saat \(warning.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))) civarında bekleniyor.") : tr("Şu an etkili.")
            let measure = warning.measure.map { $0 + "." }
            let content = UNMutableNotificationContent()
            content.title = tr("\(warning.kind.title) uyarısı")
            content.body = [time, measure, warning.kind.advice].compactMap { $0 }.joined(separator: " ")
            content.sound = (7..<23).contains(Calendar.current.component(.hour, from: date)) ? .default : nil
            try? await center.add(
                UNNotificationRequest(
                    identifier: Self.warningPrefix + warning.kind.rawValue, content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)))
            sent[warning.kind.rawValue] = date
        }
        defaults.set(sent, forKey: Self.warningDatesKey)
    }

    /// Favori takımların bilinen maçları. Liste her yenilendiğinde baştan kurulur, saati değişen maç doğru saatte gelir.
    func scheduleMatches() async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.matchPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard isEnabled else { return }
        let own = announcesMatches ? Array(SportsModel.shared.nextMatches.prefix(10)) : []
        for match in SportsDirectory.unique(own + remindedMatches) {
            let delay = match.start.timeIntervalSinceNow - matchLead.minutes * 60
            guard delay > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = match.title
            content.body = tr("\(match.league), saat \(match.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))")
            if let channel = SportsModel.shared.channels[match.id]?.first?.channel.name {
                content.body += tr("\nKanal: \(channel)")
            } else if !match.broadcasters.isEmpty {
                content.body += tr("\nOlası kanal: \(match.broadcasters.map(\.name).joined(separator: ", "))")
            }
            content.sound = .default
            try? await center.add(
                UNNotificationRequest(
                    identifier: Self.matchPrefix + match.id, content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
        }
    }

    private func removeRain() async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.rainPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
    }

    private func send(
        id: String, title: String, body: String, item: MediaItem, trigger: UNNotificationTrigger? = nil
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = AppLinks.info(for: item)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    @concurrent
    private nonisolated static func newContent(
        in catalog: Catalog, wishes: [TitleInfo], genres: Set<Genre>, after last: Int?
    ) async -> NewContent {
        NewContent(in: catalog, wishes: wishes, genres: genres, after: last)
    }

    // MARK: - Arka planda yenileme

    /// Ne zaman çalışacağına iOS karar verir, uygulama sık kullanılıyorsa daha sık çalışır.
    func planRefresh() {
        // Yeni içerik penceresi açılışta hazır olsun diye bildirimler kapalıyken de yenilenir.
        guard isEnabled || WaitingContent.isEnabled else { return BGTaskScheduler.shared.cancelAllTaskRequests() }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func refreshInBackground(_ model: AppModel) async {
        planRefresh()
        guard isEnabled || WaitingContent.isEnabled else { return }
        for kind in [MediaKind.movie, .series] where model.supports(kind) { await model.load(kind) }
        await WaitingContent.collect(from: model)
        await check(model)
    }
}
