import Foundation
import Network
import StreamCore
import SwiftUI
import WidgetKit

/// Widget'ların okuyacağı içeriği hazırlar ve uygulama çalıştığı sürece telefonun içinden verir.
@MainActor
final class WidgetUpdates {
    static let shared = WidgetUpdates()

    private var feed: WidgetFeed = {
        var feed = WidgetFeed()
        feed.teams = SportsModel.savedTeams
        return feed
    }()
    private var weather: WidgetFeed.AppWeather?
    private var listener: NWListener?
    /// Art arda açılamayan bağlantı sayısı.
    private var attempts = 0
    private var retrying: Task<Void, Never>?
    /// Widget'a verilen içerik, dokununca hemen açılabilsin diye telefonda tutulur.
    private var listed: [MediaItem] = []
    private var radioTask: Task<Void, Never>?
    /// Widget'a en son bildirilen hal.
    private var shownRadio: [String] = []
    /// Radyo widget'ının çalanı en son okuduğu an.
    private var radioReadAt = Date.distantPast
    /// Widget'ın bildiği sıradaki radyolar.
    private var planned: [WidgetFeed.Next] = []
    /// Son çalan radyoların küçük resimleri.
    private var radioPictures: [URL: Data] = [:]
    private var radioDownloads: [URL: Task<Data?, Never>] = [:]

    /// Uygulama askıya alınınca iPhone bağlantıyı kapatır, dönünce yeniden açılır.
    func start() {
        listener?.cancel()
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: WidgetFeed.port) else { return }
        // Yalnızca telefonun kendisi bağlanabilir.
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        guard let listener = try? NWListener(using: parameters) else { return retry() }
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated { WidgetUpdates.shared.answer(connection) }
        }
        listener.stateUpdateHandler = { [weak listener] state in
            MainActor.assumeIsolated {
                let updates = WidgetUpdates.shared
                guard let listener, updates.listener === listener else { return }
                switch state {
                case .ready:
                    // Bağlantı kapalıyken okuyan widget eskiyi göstermiştir.
                    if updates.attempts > 0, updates.feed.playing?.isOn == true { Self.reloadRadio() }
                    updates.attempts = 0
                case .failed, .waiting: updates.retry()
                default: break
                }
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    /// Eski bağlantı kapanmadan yenisi açılamaz. O zaman widget'lar uygulamayı kapalı sanıp hiç değişmez.
    private func retry() {
        listener?.cancel()
        listener = nil
        guard attempts < 10 else { return }
        attempts += 1
        retrying?.cancel()
        retrying = Task {
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            start()
        }
    }

    /// Widget'a yenilenmesini söylemeden önce bağlantının gerçekten yanıt verdiğine bakar, vermiyorsa yeniden açar.
    /// Yanıt alamayan widget radyo çalarken de "durdu" görünür.
    private func ensureAnswering() async {
        guard let url = URL(string: "http://127.0.0.1:\(WidgetFeed.port)\(Self.probe)") else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        for _ in 0..<4 {
            if (try? await PictureCache.unsaved.data(for: request)) != nil || Task.isCancelled { return }
            start()
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
        }
    }

    private nonisolated static let probe = "/yokla"

    private func answer(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { request, _, _, _ in
            MainActor.assumeIsolated { WidgetUpdates.shared.send(to: connection, request: request ?? Data()) }
        }
    }

    private func send(to connection: NWConnection, request: Data) {
        let line = String(decoding: request.prefix(32), as: UTF8.self)
        var body = Data()
        if line.hasPrefix("GET \(WidgetFeed.radioPath)") {
            radioReadAt = .now
            planned = feed.playing?.next ?? []
            var short = WidgetFeed()
            short.playing = feed.playing
            body = (try? JSONEncoder().encode(short)) ?? Data()
        } else if line.hasPrefix("GET \(WidgetFeed.weatherPath)") {
            body = weather.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        } else if !line.hasPrefix("GET \(Self.probe)") {
            body = (try? JSONEncoder().encode(feed)) ?? Data()
        }
        let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        if let tour = Self.choice(in: request) { Task { await RadioPlayer.shared.widgetChoiceChanged(to: tour) } }
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// "Widget'ı Düzenle"de değişen radyo seçimi. İstek `GET /?secim=... HTTP/1.1` ile başlar.
    private nonisolated static func choice(in request: Data) -> RadioTour? {
        let line = String(decoding: request, as: UTF8.self).prefix { !$0.isNewline }.split(separator: " ")
        guard line.count > 1, let items = URLComponents(string: String(line[1]))?.queryItems,
            let code = items.first(where: { $0.name == WidgetFeed.choiceKey })?.value, let tour = RadioTour(code: code),
            RadioTour.title(of: tour.list) != nil
        else { return nil }
        return tour
    }

    /// Widget ayarında seçilmiş türler. Yalnızca onların yapımları hazırlanır.
    private static func chosenGenres() async -> [(kind: String, genre: Genre)] {
        // WidgetInfo iş parçacıkları arasında taşınamaz, yalnızca metinler alınır.
        let chosen = await withCheckedContinuation { (continuation: CheckedContinuation<[[String]], Never>) in
            WidgetCenter.shared.getCurrentConfigurations { result in
                let widgets = (try? result.get()) ?? []
                continuation.resume(returning: widgets.compactMap { widget in
                    widget.widgetConfigurationIntent(of: TitleChoice.self)?.genre.map { [widget.kind, $0.id] }
                })
            }
        }
        return Set(chosen).compactMap { pair in Genre(rawValue: pair[1]).map { (kind: pair[0], genre: $0) } }
    }

    /// Widget'ta yeni bir tür seçildiyse uygulamaya dönünce hazırlanır.
    func updateIfGenresChanged(_ model: AppModel) async {
        let keys = await Self.chosenGenres().map { TitleChoice.key(kind: $0.kind, genre: $0.genre.rawValue) }
        if keys.contains(where: { feed.genres?[$0] == nil }), !feed.movies.isEmpty || !feed.series.isEmpty { await update(model) }
    }

    func update(_ model: AppModel) async {
        listed = []
        let addons = Set(model.sources.filter { $0.kind == .addon }.map(\.id))
        func newest(_ kind: MediaKind) async -> [WidgetFeed.Title] {
            let items = (model.catalog(of: kind)?.newest ?? []).filter { item in !(item.sourceID.map(addons.contains) ?? false) }
            return await titles(items.alternatingSources().prefix(24).map { ($0, nil) }, model)
        }
        let movies = await newest(.movie)
        let series = await newest(.series)
        let watching = await titles(model.continueWatching.prefix(8).map { ($0.item, $0.fraction) }, model)
        var seen = Set<String>()
        let known = (model.favorites + model.recents).filter { $0.kind == .live && seen.insert($0.id).inserted }
        let channels = await titles(known.prefix(16).map { ($0, nil) }, model)
        let picks = await titles(Self.picks(model, without: addons).map { ($0, nil) }, model)
        var genres: [String: [WidgetFeed.Title]] = [:]
        for (kind, genre) in await Self.chosenGenres() {
            let kinds: [MediaKind] = kind == "sonFilmler" ? [.movie] : kind == "sonDiziler" ? [.series] : [.movie, .series]
            var items = kinds.flatMap { model.catalog(of: $0)?.genres.first { $0.genre == genre }?.items ?? [] }
                .filter { item in !(item.sourceID.map(addons.contains) ?? false) }
            if kinds.count == 1 { items.sort { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) } } else { items.shuffle() }
            genres[TitleChoice.key(kind: kind, genre: genre.rawValue)] = await titles(items.prefix(16).map { ($0, nil) }, model)
        }
        guard !Task.isCancelled else { return }
        feed.genres = genres
        AppLinks.keep(listed)
        listed = []
        (feed.movies, feed.series, feed.watching, feed.picks) = (movies, series, watching, picks)
        feed.channels = channels
        for kind in ["kanallarim", "sonFilmler", "sonDiziler", "devamEt", "neIzlemeli", "sonFilmlerAyarsiz", "sonDizilerAyarsiz"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    /// Rastgele türlerden rastgele film ve diziler.
    private static func picks(_ model: AppModel, without addons: Set<UUID>) -> [MediaItem] {
        var picks: [MediaItem] = []
        for kind in [MediaKind.movie, .series] {
            let genres = (model.catalog(of: kind)?.genres ?? []).filter { !$0.items.isEmpty }
            for _ in 0..<24 where picks.count < (kind == .movie ? 10 : 16) {
                guard let item = genres.randomElement()?.items.randomElement(), item.artworkURL != nil,
                    !(item.sourceID.map(addons.contains) ?? false), !picks.contains(where: { $0.id == item.id })
                else { continue }
                picks.append(item)
            }
        }
        return picks.shuffled()
    }

    private static let weatherKinds = [
        "hava", "havaYalnizSimdi", "havaGenel", "havaAyrinti", "havaGunler", "havaSimdi", "havaSaatlik", "havaGunluk",
        "havaSaatlikAyrinti", "havaTahmin", "yagmur", "radar", "havaAyarsiz", "radarAyarsiz",
    ]

    /// Hava widget'ları uygulamadaki dereceyi göstersin. Uygulamada başka bir yer seçiliyse `weather` boştur.
    func weatherChanged(_ weather: Weather?) {
        self.weather = weather.map { WidgetFeed.AppWeather(weather: $0, date: .now) }
        for kind in Self.weatherKinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    /// Favori takım widget'ı maçları kendisi sorar, uygulama yalnızca hangi takımlar olduğunu söyler.
    func teamsChanged(_ teams: [SportsTeam]) {
        feed.teams = teams
        WidgetCenter.shared.reloadTimelines(ofKind: "mac")
    }

    private func titles(_ items: [(MediaItem, Double?)], _ model: AppModel) async -> [WidgetFeed.Title] {
        var titles: [WidgetFeed.Title] = []
        listed += items.map(\.0)
        for (item, progress) in items {
            var title = WidgetFeed.Title(
                id: item.id, name: item.name, source: model.sourceName(of: item), link: AppLinks.url(for: item), progress: progress)
            if let url = item.artworkURL { title.picture = await WidgetPicture.load(url) }
            titles.append(title)
        }
        return titles
    }

    /// Radyo başlayınca, durunca veya şarkı değişince çağrılır.
    func radioChanged(_ radio: RadioPlayer) {
        // Arka planda çalan film veya kanal radyo widget'ında görünmez.
        guard !radio.isVideoSound else {
            radioTask?.cancel()
            shownRadio = []
            guard feed.playing?.isOn == true else { return }
            feed.playing?.isOn = false
            return Self.reloadRadio()
        }
        // Şarkıcının resmi, o yoksa radyonun simgesi.
        let pictures = [radio.picture, radio.station?.logo].compactMap(\.self)
        let upcoming = radio.upcoming
        // Bağlanma ve çalma haberleri widget'ta bir şey değiştirmez. Çok yenilenen widget'ı iPhone geciktirir.
        var shown = [radio.station?.id, radio.song?.title, radio.song?.artist, radio.playingList, radio.widgetStation].map { $0 ?? "" }
        shown += pictures.map(\.absoluteString) + upcoming.map { $0.station.id }
        shown += ["\(radio.isOn) \(radio.isScanning) \(radio.isPinned) \(radio.scanSeconds ?? 0)"]
        shown += ["\(UIApplication.shared.applicationState == .background)"]
        guard shown != shownRadio else { return }
        shownRadio = shown
        // Widget bu geçişi önceden biliyorsa kendisi yapar. Gezerken şarkı adı ve resim için de seyrek yenilenir:
        // iPhone çok yenilenen widget'ı bir süre hiç yenilemez, o zaman eski radyoda kalır.
        let isSameRadio = feed.playing?.isOn == radio.isOn && feed.playing?.station.id == radio.station?.id
            && feed.playing?.isPinned == radio.isPinned && feed.playing?.isMoving == radio.isScanning
        let isExpected = planned.contains { $0.station.id == radio.station?.id && abs($0.start.timeIntervalSinceNow) < 5 }
        let isCalm = radio.isScanning && !radio.isPinned && radio.isOn && (isSameRadio || isExpected)
        radioTask?.cancel()
        let next = upcoming.map { coming in
            WidgetFeed.Next(station: coming.station, start: coming.start, picture: coming.station.logo.flatMap { self.radioPictures[$0] })
        }
        // Widget düğmeye basılınca hemen okur: çalan radyo resim beklenmeden yazılır, resim gelince eklenir.
        feed.playing = radio.station.map {
            WidgetFeed.Playing(
                station: $0.shareable, song: radio.song?.title, artist: radio.song?.artist, isOn: radio.isOn,
                picture: pictures.lazy.compactMap { self.radioPictures[$0] }.first, startedBy: radio.widgetStation,
                isMoving: radio.isScanning, isPinned: radio.isPinned, list: radio.playingList, next: next)
        }
        radioTask = Task {
            if isCalm {
                _ = await addPictures(pictures, reloads: false)
                let wait = 20 + radioReadAt.timeIntervalSinceNow
                guard (try? await Task.sleep(for: .seconds(max(0, wait)))) != nil else { return }
            } else {
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
            await ensureAnswering()
            guard !Task.isCancelled else { return }
            let changedAt = Date.now
            Self.reloadRadio()
            async let reading: Void = repeatUntilRead(since: changedAt)
            if !isCalm, await addPictures(pictures, reloads: true) { Self.reloadRadio() }
            await reading
        }
    }

    /// Çalanın ve sıradakilerin resimleri. Sıradakinin resmi önceden iner, geçince hemen görünür.
    private func addPictures(_ pictures: [URL], reloads: Bool) async -> Bool {
        var isNew = false
        if !pictures.contains(where: { radioPictures[$0] != nil }) {
            for url in pictures {
                guard let picture = await radioPicture(url) else { continue }
                guard !Task.isCancelled else { return false }
                feed.playing?.picture = picture
                isNew = true
                break
            }
            if isNew, reloads { Self.reloadRadio() }
        }
        var hasNext = false
        for (index, next) in (feed.playing?.next ?? []).prefix(3).enumerated() where next.picture == nil {
            guard let logo = next.station.logo, let picture = await radioPicture(logo) else { continue }
            guard !Task.isCancelled else { return false }
            feed.playing?.next?[index].picture = picture
            hasNext = true
        }
        return hasNext && !Task.isCancelled
    }

    /// iPhone yenileme isteğini bazen atlar. Widget okumadıysa yeniden istenir.
    private func repeatUntilRead(since start: Date) async {
        for seconds in [3, 6, 12] {
            guard (try? await Task.sleep(for: .seconds(seconds))) != nil, radioReadAt < start else { return }
            await ensureAnswering()
            guard !Task.isCancelled else { return }
            Self.reloadRadio()
        }
    }

    private static func reloadRadio() {
        for kind in ["simdiCalan", "radyo"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    /// Şarkı veya durum değişince indirme yarıda kesilip baştan başlamaz. Açılmayan resim sonraki haberde yeniden denenir.
    private func radioPicture(_ url: URL) async -> Data? {
        if radioPictures.count > 40 { radioPictures = [:] }
        // Çentikte ve kilit ekranında görünen resim zaten indiyse aynısı kullanılır.
        if let data = LockScreenArtwork.downloaded(url), let picture = WidgetPicture.shrink(data, width: 480) {
            radioPictures[url] = picture
            return picture
        }
        let download = radioDownloads[url] ?? Task { await WidgetPicture.load(url, width: 480) }
        radioDownloads[url] = download
        let picture = await download.value
        radioDownloads[url] = nil
        if let picture { radioPictures[url] = picture }
        return picture
    }
}

struct WidgetContent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                WidgetUpdates.shared.start()
                Task { await WidgetUpdates.shared.updateIfGenresChanged(model) }
            }
            .task(id: shown) {
                // Listeler hesap hesap gelir, sonuncusu beklenir.
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                await WidgetUpdates.shared.update(model)
            }
    }

    private var shown: [String] {
        var items: [MediaItem] = []
        for kind in [MediaKind.movie, .series] { items += model.catalog(of: kind)?.newest ?? [] }
        items += model.favorites.filter { $0.kind == .live }.prefix(16)
        items += model.recents.filter { $0.kind == .live }.prefix(8)
        return items.map(\.id) + model.continueWatching.prefix(8).map(\.id)
    }
}
