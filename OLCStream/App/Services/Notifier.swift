import BackgroundTasks
import Foundation
import Observation
import StreamCore
import UserNotifications

/// Telefonun kendi ürettiği bildirimler. Sunucu yoktur, yeni içerik listeler yenilendikçe fark edilir.
@MainActor
@Observable
final class Notifier {
    static let refreshTask = "com.oaksoye09.OlcPlayer.yenile"
    static let enabledKey = "bildirimler"
    static let genresKey = "bildirimTurleri"
    static let wishesKey = "beklenenler"
    static let episodesKey = "bolumBildirimi"
    private static let datesKey = "sonGorulenIcerik"
    private static let episodeCheckKey = "sonBolumBakisi"
    private static let episodePrefix = "bolum-"
    private static let programmePrefix = "program-"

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
    /// Hatırlatması kurulan programlar.
    private(set) var reminders: Set<String> = []

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var center: UNUserNotificationCenter { .current() }
    @ObservationIgnored private var isChecking = false

    init() {
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        announcesEpisodes = defaults.object(forKey: Self.episodesKey) as? Bool ?? true
        genres = Self.savedGenres
        wishes = Self.savedWishes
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
        genres = Self.savedGenres
        wishes = Self.savedWishes
        announcesEpisodes = defaults.object(forKey: Self.episodesKey) as? Bool ?? true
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
            id: id, title: programme.title, body: "\(channel.name) kanalında başlıyor.", item: channel,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        reminders.insert(id)
    }

    // MARK: - Yeni içerik

    /// Listeler yenilendikten sonra çağrılır.
    func check(_ model: AppModel) async {
        guard isEnabled, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        for kind in [MediaKind.movie, .series] {
            guard let catalog = model.catalog(of: kind) else { continue }
            await announce(catalog, kind: kind)
        }
        await scheduleEpisodes(model)
    }

    private func announce(_ catalog: Catalog, kind: MediaKind) async {
        let key = "\(Self.datesKey).\(kind.rawValue)"
        let last = defaults.object(forKey: key) as? Int
        let (wishes, genres) = (wishes.filter { $0.kind == kind }, genres)
        let new = await Self.newContent(in: catalog, wishes: wishes, genres: genres, after: last)
        for arrival in new.arrivals {
            await send(
                id: "geldi-\(arrival.title.id)", title: "\(arrival.title.name) geldi",
                body: "Beklediğin \(kind == .movie ? "film" : "dizi") artık hesabında. Açmak için dokun.",
                item: arrival.item)
        }
        if !new.arrivals.isEmpty {
            let arrived = Set(new.arrivals.map(\.title.id))
            self.wishes.removeAll { arrived.contains($0.id) }
            saveWishes()
        }
        for addition in new.additions {
            let names = addition.items.prefix(3).map(\.name).joined(separator: ", ")
            await send(
                id: "yeni-\(kind.rawValue)-\(addition.genre.rawValue)",
                title: "\(addition.genre.rawValue): \(addition.items.count) yeni \(kind == .movie ? "film" : "dizi")",
                body: names, item: addition.items[0])
        }
        if new.newestDate > 0 { defaults.set(new.newestDate, forKey: key) }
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
                id: episode.id, title: episode.series.name, body: "Yeni bölüm bugün yayınlanıyor: \(episode.text)",
                item: episode.series,
                trigger: UNCalendarNotificationTrigger(dateMatching: episode.date, repeats: false))
        }
        defaults.set(Date.now, forKey: Self.episodeCheckKey)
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
        guard isEnabled else { return BGTaskScheduler.shared.cancelAllTaskRequests() }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func refreshInBackground(_ model: AppModel) async {
        planRefresh()
        guard isEnabled else { return }
        for kind in [MediaKind.movie, .series] where model.supports(kind) { await model.load(kind) }
        await check(model)
    }
}
