import AVKit
import StreamCore
import SwiftUI

struct PlayRequest: Hashable {
    let title: String
    let video: Video
    /// Dizide bu bölümden sonra gelenler.
    var upcoming: [Episode] = []
    /// Dizide bu bölümden öncekiler, sırasıyla.
    var earlier: [Episode] = []
    /// Oynayan bir kameraysa kendisi.
    var camera: TrafficCamera?

    var next: PlayRequest? {
        guard case .episode(let current, let series) = video, let episode = upcoming.first else { return nil }
        return PlayRequest(
            title: episode.title, video: .episode(episode, series: series), upcoming: Array(upcoming.dropFirst()),
            earlier: earlier + [current])
    }

    var previous: PlayRequest? {
        guard case .episode(let current, let series) = video, let episode = earlier.last else { return nil }
        return PlayRequest(
            title: episode.title, video: .episode(episode, series: series), upcoming: [current] + upcoming,
            earlier: Array(earlier.dropLast()))
    }

    /// HDR adayı: adında 4K veya HDR geçen film. Otomatik oynatıcı seçimi buna bakar.
    fileprivate var hintsHDR: Bool {
        guard let name = watched?.item.name else { return false }
        return name.range(of: "4k|uhd|hdr|2160|dolby ?vision", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// İzleme geçmişinde tutulan içerik.
    fileprivate var watched: (item: MediaItem, episode: WatchProgress.EpisodeMark?)? {
        switch video {
        case .movie(let item): (item, nil)
        case .episode(let episode, let series): (series, episode.mark)
        case .direct: nil
        }
    }
}

/// Film ve bölüm oynatma ekranı.
struct VideoScreen: View {
    @Environment(AppModel.self) private var model
    static let playsNext = "otomatikBolum"

    @AppStorage(VideoScreen.playsNext) private var playsNext = true
    @State private var request: PlayRequest
    @State private var url: URL?
    @State private var choices: [StreamChoice] = []
    @State private var failure: String?
    @State private var page: URL?
    /// `url` değerinin ait olduğu içerik.
    @State private var opened: PlayRequest?

    @State private var subtitles = OnlineSubtitles()
    @State private var info: TitleInfo?
    /// Sunucunun bildirdiği jenerikler.
    @State private var skips: [SkipSpan] = []
    @State private var landscape = LandscapeStart()
    @State private var screen = ScreenShape.shared

    init(request: PlayRequest) {
        _request = State(initialValue: request)
    }

    /// Dizi en son bir haftadan uzun süre önce mi izlendi.
    private var isBackAfterBreak: Bool {
        guard let series = request.watched?.item else { return false }
        let dates = model.variants(of: series).compactMap { model.progress.latest(of: $0)?.date }
        guard let last = dates.max() else { return false }
        return last.timeIntervalSinceNow < -7 * 24 * 3600
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea(edges: screen.isLandscape ? .all : [])
            if url != nil {
                PlayerSurface(
                    url: $url, choices: choices, about: about, start: start, prefersHDR: request.hintsHDR,
                    kind: request.watched?.item.kind, countedName: request.watched?.item.name ?? request.title,
                    subtitles: request.watched == nil ? nil : subtitles, skips: skips,
                    playNext: request.next == nil ? nil : { playNext() }, note: note
                ) {
                    if playsNext { playNext() }
                }
                .overlay(alignment: .top) {
                    // Yarıda kalan bölüme dönünce veya art arda izlerken özet gerekmez.
                    if let last = request.earlier.last, opened == request, start == 0, isBackAfterBreak {
                        RecapCard(episode: last)
                            .id(last)
                            .padding(.horizontal)
                            .padding(.top, screen.isLandscape ? 60 : 100)
                    }
                }
            } else if let failure {
                VStack(spacing: 12) {
                    Text(failure)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    if let page {
                        Link(tr("Sayfasında aç"), destination: page).mainButton()
                    }
                }
                .padding()
            } else {
                ProgressView().tint(.white)
            }
        }
        .stopsRadio()
        .measuresScreen()
        .onAppear { landscape.begin() }
        .onDisappear { TraktAccount.shared.stopped() }
        .task(id: request) {
            guard opened != request else { return }
            failure = nil
            do {
                let found = try await model.streams(for: request.video)
                guard !Task.isCancelled else { return }
                opened = request
                choices = found
                url = found.first?.url
            } catch {
                guard !Task.isCancelled else { return }
                url = nil
                choices = []
                if case .onlyOnPage(let address)? = error as? AddonError { page = address }
                failure = error.userMessage
            }
        }
        .task(id: request) {
            info = nil
            guard let watched = request.watched else { return }
            subtitles.reset()
            let info = await model.info(for: watched.item)
            guard !Task.isCancelled else { return }
            self.info = info
            await subtitles.find(imdbID: info?.id, episode: watched.episode)
        }
        .task(id: request) {
            skips = []
            let found = await model.skips(of: request.video)
            if !Task.isCancelled { skips = found }
        }
        .navigationTitle(request.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let previous = request.previous {
                Button(tr("Önceki bölüm"), systemImage: "backward.end.fill") { request = previous }
            }
            if request.next != nil {
                Button(tr("Sonraki bölüm"), systemImage: "forward.end.fill") { playNext() }
            }
        }
    }

    private var about: PlayingTitle {
        let episode = request.watched?.episode.map { tr("Sezon \($0.season), Bölüm \($0.number)") }
        return PlayingTitle(title: request.title, episode: episode, info: info, camera: request.camera, item: request.watched?.item)
    }

    private var start: Double {
        guard let watched = opened?.watched else { return 0 }
        return model.progress.resumePoint(watched.item, episode: watched.episode) ?? 0
    }

    private func playNext() {
        if let next = request.next { request = next }
    }

    private func note(position: Double, length: Double) {
        guard let opened, let watched = opened.watched else { return }
        var next: WatchProgress.EpisodeMark?
        if case .episode(let episode, _)? = opened.next?.video { next = episode.mark }
        TraktAccount.shared.watching(
            TraktTitle(imdbID: info?.id, episode: watched.episode), position: position, length: length)
        model.updateProgress {
            $0.note(watched.item, episode: watched.episode, position: position, length: length, next: next)
        }
    }
}

private struct PlayerSurface: View {
    @Binding var url: URL?
    let choices: [StreamChoice]
    let about: PlayingTitle
    let start: Double
    let prefersHDR: Bool
    /// İstatistikte sayılacağı tür. Hesap içeriği değilse `nil`.
    let kind: MediaKind?
    let countedName: String
    let subtitles: OnlineSubtitles?
    let skips: [SkipSpan]
    let playNext: (() -> Void)?
    let note: (_ position: Double, _ length: Double) -> Void
    let ended: () -> Void
    @AppStorage(PlayerEngine.storageKey) private var engine = ""
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic
    @Enhancement private var enhancement
    @AppStorage(LiveSettings.controlSeconds) private var controlSeconds = LiveSettings.defaultControlSeconds
    @State private var screen = ScreenShape.shared
    @Environment(WeatherModel.self) private var weather
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var playback = Playback()
    @State private var showsSettings = false
    @State private var choosesTV = false
    /// iPhone'un oynatıcısı düğmelerinin göründüğünü bildirmez, üst tuşlar dokununca gelir.
    @State private var showsBar = true
    @State private var touches = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea(edges: screen.isLandscape ? .all : [])
            if let failure = playback.failure {
                VStack(spacing: 12) {
                    Text(failure)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button(tr("Yeniden dene")) { open(at: playback.place) }
                        .mainButton()
                }
                .padding()
            } else if let embedded = playback.embedded {
                EmbeddedScreen(playback: embedded, about: about, toggleFloating: playback.toggleFloating)
                    .overlay(alignment: .top) { TVOutputNotice().padding(.top, 90) }
                if let subtitles { CaptionView(subtitles: subtitles, time: { embedded.time }) }
            } else {
                GeometryReader { screen in
                    SystemPlayer(
                        player: playback.player, overlay: overlay, ratio: ratio, screen: screen.size, showsBar: showsBar
                    ) {
                        touches += 1
                        withAnimation { showsBar = true }
                    }
                }
                .ignoresSafeArea(edges: screen.isLandscape ? .all : [])
                .playerBar(showsBar: showsBar)
                // Düğmelerinin arasında kendi ses tuşu var, çubuklar yalnızca kaydırırken görünür.
                .playerLevels(sideSpace: screen.isLandscape ? 60 : 14, hasOwnGesture: true)
                .changesRatioByTouch(isSystemPlayer: true)
                .task(id: touches) {
                    try? await Task.sleep(for: .seconds(controlSeconds))
                    if !Task.isCancelled, !SpokenControls.stay { withAnimation { showsBar = false } }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            SkipButtons(skips: skips, playNext: playNext, position: { playback.position }, seek: playback.seek)
                .padding(.trailing, screen.isLandscape ? 60 : 20)
                .padding(.bottom, 100)
        }
        .overlay { LongWaitNotice(reason: playback.longWait, isWaiting: playback.isWaiting, hasChoices: choices.count > 1).offset(y: 76) }
        .onChange(of: ConnectionState.shared.isOffline) { _, isOffline in
            // İnternet gelince film kaldığı yerden sürer.
            if !isOffline, playback.failure != nil { open(at: playback.place) }
        }
        .modifier(MutedSubtitles(subtitles: subtitles))
        .onChange(of: about.item, initial: true) { playback.item = about.item }
        // Tam ekrana geçiş bu ekranı yeniden gösterebilir, yayın baştan başlatılmaz.
        .onAppear { if !playback.hasStarted { open(at: playback.lastPosition > 0 ? playback.lastPosition : start) } }
        .onChange(of: about.title, initial: true) { playback.title = about.title }
        .onDisappear {
            report()
            playback.leave()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            playback.embedded?.pauseInBackground()
        }
        .onChange(of: engine) { open(at: playback.place) }
        .onChange(of: url) { open(at: start) }
        .countsWatching(kind, name: countedName) { playback.isPlaying }
        .onChange(of: playback.endings) {
            report()
            ended()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                report()
            }
        }
        .toolbar {
            // Öteki oynatıcılarda bu düğme görüntünün üstündedir.
            if playback.embedded == nil { RatioButton(choices: PictureRatio.common) { touches += 1 } }
            Button(screen.isLandscape ? tr("Dik çevir") : tr("Yan çevir"), systemImage: "rotate.right") {
                LivePlayerView.rotate(to: screen.isLandscape ? .portrait : .landscape)
            }
            Button(tr("Televizyona gönder"), systemImage: "tv.badge.wifi") { choosesTV = true }
            Button(tr("Ayarlar"), systemImage: "slider.horizontal.3") { showsSettings = true }
        }
        .sendsToTV(isChoosing: $choosesTV, usesEmbedded: { playback.embedded != nil }) {
            report()
            open(at: playback.place)
        }
        .sheet(isPresented: $showsSettings) {
            PlayerSettingsView(
                about: about, subtitles: subtitles, embedded: playback.embedded, badges: playback.badges,
                choices: choices, stream: $url, speed: $playback.speed,
                pause: {
                    report()
                    playback.pause()
                },
                handedOver: {
                    showsSettings = false
                    dismiss()
                })
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .AVPlayerItemFailedToPlayToEndTime)
                .receive(on: DispatchQueue.main)
        ) { notification in
            guard let item = notification.object as? AVPlayerItem, item === playback.player.currentItem else { return }
            playback.connectionLost()
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .AVPlayerItemDidPlayToEndTime)
                .receive(on: DispatchQueue.main)
        ) { notification in
            guard let item = notification.object as? AVPlayerItem, item === playback.player.currentItem else { return }
            playback.ended()
        }
    }

    private func open(at position: Double) {
        if let url { playback.start(url, at: position, prefersHDR: prefersHDR, isCamera: about.camera != nil) }
    }

    /// Altyazı ve durdurunca çıkan bilgi, iPhone'un oynatıcısının kendi katmanına konur.
    private var overlay: some View {
        ZStack {
            if enhancement.isOn { EnhancedVideo(player: playback.player, ratio: ratio, plan: enhancement) }
            if let camera = about.camera, !playback.hasPlayed { CameraPoster(camera: camera) }
            // Oynatıcının kendi düğmeleri köşelerdedir. Bu katman uygulamanın ortamını almaz, hava elden verilir.
            PlacedClockWeather(usual: .top, bottomSpace: 70).environment(weather)
            ConnectionBadge(sourceID: about.item?.sourceID, model: model, bottomSpace: 70)
            if playback.showsPauseInfo { PauseInfo(about: about).transition(.opacity) }
            if let subtitles {
                CaptionView(
                    subtitles: subtitles, time: { playback.player.currentTime().seconds },
                    speaking: { playback.player.volume = $0 ? 0.3 : 1 })
            }
        }
        .animation(.easeInOut, value: playback.showsPauseInfo)
        .animation(.easeOut(duration: 0.2), value: playback.hasPlayed)
    }

    private func report() {
        if let (position, length) = playback.position { note(position, length) }
    }
}

/// Film uzun süre beklerken yükleme halkasının altında nedeni yazar.
private struct LongWaitNotice: View {
    let reason: LongWait.Reason?
    let isWaiting: Bool
    let hasChoices: Bool

    private var line: String? {
        if isWaiting, ConnectionState.shared.isOffline { return tr("İnternet yok") }
        return reason.map { text(of: $0) }
    }

    var body: some View {
        if let line {
            Text(line)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.black.opacity(0.6), in: .rect(cornerRadius: 14))
                .padding(.horizontal, 30)
                .allowsHitTesting(false)
        }
    }

    private func text(of reason: LongWait.Reason) -> String {
        var line = tr("Sunucudan veri gelmiyor.")
        if case .slow(let speed) = reason {
            let number = speed.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))
            line = tr("İnternet bu video için yavaş: \(number) Mbit/sn.")
        }
        return hasChoices ? line + tr(" Ayarlar'dan başka sürümünü deneyebilirsin.") : line
    }
}

/// Canlı görüntü gelene kadar kameranın son fotoğrafı.
private struct CameraPoster: View {
    let camera: TrafficCamera

    var body: some View {
        ZStack(alignment: .bottom) {
            AsyncImage(url: camera.picture) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(tr("Canlı görüntü geliyor"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.6), in: .capsule)
                .padding(.bottom, 80)
        }
        .transition(.opacity)
    }
}

@MainActor
@Observable
private final class Playback {
    let player = AVPlayer()
    private(set) var failure: String?
    /// Görüntü şu an ilerlemiyor.
    private(set) var isWaiting = false
    /// AVPlayer videoyu açamadığında onun yerini alır.
    private(set) var embedded: (any EmbeddedPlayback)?
    @ObservationIgnored private var engines: [PlayerEngine] = []
    @ObservationIgnored private var engine = PlayerEngine.system
    @ObservationIgnored private var openLimit: Task<Void, Never>?
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// Kopan bağlantı kaçıncı kez kuruluyor. Video bir dakika düzgün oynayınca sıfırlanır.
    @ObservationIgnored private var losses = 0
    @ObservationIgnored private var isRecovering = false
    /// Bağlantının en son koptuğu saniye.
    @ObservationIgnored private var lostAt: Double?
    /// Oynarken saniyede bir okunan yer ve uzunluk. Kapanan oynatıcı bunları sıfırlayabilir.
    @ObservationIgnored private var clock = (time: 0.0, length: 0.0)
    /// Sunucuların AVPlayer ile üst üste açılmayan dosyaları, sunucu ve dosya türüne göre.
    private static var systemFailures: [String: Int] = [:]
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var floating: Task<Void, Never>?
    private(set) var hasStarted = false
    /// Bu yayın hiç oynamaya başladı mı.
    private(set) var hasPlayed = false
    @ObservationIgnored private var isCamera = false
    /// Bu videoda ekrana görüntü geldi mi.
    @ObservationIgnored private var hasPicture = false
    @ObservationIgnored private var pictureCheck: Task<Void, Never>?
    /// Görüntü vermeden yalnızca ses çalan ilk oynatıcı. Ötekiler de görüntü vermezse ona dönülür.
    @ObservationIgnored private var firstSound: PlayerEngine?
    @ObservationIgnored private var soundTries = 0
    @ObservationIgnored private var acceptsSound = false
    @ObservationIgnored private var openTimeouts = 0
    /// Videoyu görüntüsüyle açmış oynatıcılar. Uygulama açıkken aynı video doğrudan onunla başlar.
    private static var knownEngines: [URL: PlayerEngine] = [:]
    /// Sesi hatırlanan dizi.
    @ObservationIgnored var item: MediaItem?
    var title = "" {
        didSet { player.currentItem?.setTitle(title) }
    }
    /// Video her bittiğinde artar.
    private(set) var endings = 0
    @ObservationIgnored private(set) var lastPosition = 0.0
    /// Video açılınca gidilecek saniye.
    @ObservationIgnored private var pendingStart = 0.0
    /// Gömülü oynatıcıyı kalınan yere götüren iş. Oraya varılınca `pendingStart` sıfırlanır.
    @ObservationIgnored private var resuming: Task<Void, Never>?
    /// Açık oynatıcıya inen veri.
    @ObservationIgnored private var arriving = ArrivingData()
    @ObservationIgnored private var waiting = LongWait()
    @ObservationIgnored private var shownTime = 0.0
    /// Video uzun süredir bekliyorsa nedeni.
    private(set) var longWait: LongWait.Reason?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var pauseObservation: NSKeyValueObservation?
    @ObservationIgnored private var pauseDelay: Task<Void, Never>?
    /// iPhone'un oynatıcısı bir süredir duruyor.
    private(set) var showsPauseInfo = false
    /// Sonraki bölümde de sürer.
    var speed: Float = 1 {
        didSet {
            embedded?.speed = speed
            player.defaultRate = speed
            if player.rate > 0 { player.rate = speed }
        }
    }

    init() {
        pauseObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.pauseChanged() }
        }
    }

    var isPlaying: Bool {
        if let embedded { return embedded.phase == .playing }
        return player.timeControlStatus == .playing
    }

    var badges: [String] { embedded?.badges ?? StreamFormat.badges(of: player.currentItem) }

    private func pauseChanged() {
        pauseDelay?.cancel()
        if player.timeControlStatus == .playing {
            hasPlayed = true
            isRecovering = false
            openLimit?.cancel()
            if embedded == nil, let item = player.currentItem {
                checkPicture(time: { item.currentTime().seconds }) { [weak self] in
                    // AirPlay'de görüntü televizyondadır.
                    item.presentationSize != .zero || self?.player.isExternalPlaybackActive != false
                }
            }
            // Görüntü gelince tampon sınırı kalkar, yayın takılmaz.
            if isCamera { player.currentItem?.preferredForwardBufferDuration = 0 }
        }
        guard player.timeControlStatus == .paused, player.currentItem?.status == .readyToPlay else {
            showsPauseInfo = false
            return
        }
        // Kısa duraklamada ve ileri sararken ekran karartılmaz.
        pauseDelay = Task {
            try? await Task.sleep(for: .seconds(LiveSettings.chosenControlSeconds))
            if !Task.isCancelled { showsPauseInfo = true }
        }
    }

    /// Uzunluğu bilinmeyen (canlı) videoda ve açılırken `nil`.
    var position: (Double, Double)? {
        let time: Double
        let length: Double
        if let embedded {
            (time, length) = (embedded.time, embedded.length)
        } else {
            guard let item = player.currentItem else { return nil }
            (time, length) = (item.currentTime().seconds, item.duration.seconds)
        }
        // Kalınan yere henüz gidilmediyse baştaki saniyeler kaydın üzerine yazılmaz.
        guard pendingStart == 0, time.isFinite, length.isFinite, length > 0 else { return nil }
        lastPosition = time
        return (time, length)
    }

    /// Oynatıcı değişince sürülecek yer. Açılırken ya da kalınan yere giderken istenen yerdir.
    var place: Double {
        _ = position
        return lastPosition
    }

    func pause() {
        player.pause()
        embedded?.pause()
    }

    /// Gömülü oynatıcının küçük penceresi. Açılamazsa video, penceresi olan KSPlayer'da kaldığı yerden sürer.
    func toggleFloating() {
        guard let current = embedded else { return }
        if current.isFloating { return current.toggleFloating() }
        floating?.cancel()
        floating = Task {
            if await current.float() { return }
            guard !Task.isCancelled, embedded === current, !(current is KSPlayback), let url else { return }
            // KSPlayer açamazsa önceki oynatıcıya dönülür.
            let previous: PlayerEngine = PlayerEngine.inUse(current)
            pendingStart = pendingStart > 0 ? pendingStart : current.time
            engines = [.ksplayer, previous] + engines
            openNext(url)
            (embedded as? KSPlayback)?.floatWhenPossible()
        }
    }

    func seek(to seconds: Double) {
        if let embedded { return embedded.seek(to: seconds) }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    private func finish() {
        endings += 1
    }

    /// Bağlantı kopunca bazı sunucular videoyu bitmiş gösterir. Sonuna gelinmediyse kaldığı yerden sürer.
    func ended() {
        var time = clock.time
        if embedded == nil, let now = player.currentItem?.currentTime().seconds, now.isFinite { time = now }
        if let embedded, embedded.time > 1 { time = embedded.time }
        let left = clock.length - time
        let isSamePlace = lostAt.map { abs($0 - time) < 5 } ?? false
        guard !isCamera, clock.length > 0, left > max(60, clock.length * 0.05), !isSamePlace, losses < Self.waits.count else {
            return finish()
        }
        clock.time = time
        recover()
    }

    func start(_ url: URL, at position: Double, prefersHDR: Bool = false, isCamera: Bool = false) {
        self.isCamera = isCamera
        hasPlayed = false
        player.audiovisualBackgroundPlaybackPolicy = LiveSettings.playsInBackground ? .continuesIfPossible : .pauses
        pendingStart = position
        lastPosition = position
        hasStarted = true
        failure = nil
        (waiting, longWait) = (LongWait(), nil)
        self.url = url
        recovery?.cancel()
        recovery = nil
        (losses, isRecovering, lostAt, clock) = (0, false, nil, (position, 0))
        (hasPicture, firstSound, soundTries, acceptsSound, openTimeouts) = (false, nil, 0, false, 0)
        floating?.cancel()
        // Sessiz moddayken de ses gelsin.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback)
        try? audio.setActive(true)
        let chosen = PlayerEngine(rawValue: UserDefaults.standard.string(forKey: PlayerEngine.storageKey) ?? "")
        engines = PlayerEngine.order(chosen: chosen, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url), prefersHDR: prefersHDR)
        engines = PlayerEngine.orderForTV(engines, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url))
        // Bu sunucunun aynı tür dosyalarını AVPlayer art arda açamadıysa boşuna beklenmez.
        if chosen == nil, !isCamera, engines.count > 1, engines.first == .system, !TVOutput.shared.isOn,
            Self.systemFailures[Self.kind(of: url), default: 0] >= 2 {
            engines.append(engines.removeFirst())
        }
        if chosen == nil, !TVOutput.shared.isOn, let known = Self.knownEngines[url], let index = engines.firstIndex(of: known) {
            engines.insert(engines.remove(at: index), at: 0)
        }
        openNext(url)
        watchClock()
    }

    private static func kind(of url: URL) -> String { "\(url.host ?? "") \(url.pathExtension.lowercased())" }

    // MARK: - Kopan bağlantı

    /// Yeniden bağlanmadan önceki beklemeler (saniye).
    private static let waits = [0.5, 3, 8]

    /// Açılmayan video sıradaki oynatıcıyla denenir, oynarken kopan aynı oynatıcıyla kaldığı yerden sürer.
    private func failed(_ url: URL) {
        if (hasPlayed && (hasPicture || acceptsSound || isCamera)) || isRecovering { return recover() }
        if engine == .system { Self.systemFailures[Self.kind(of: url), default: 0] += 1 }
        openNext(url)
    }

    /// Ses gelip görüntü gelmiyorsa video, kaldığı yerden sıradaki oynatıcıda sürer.
    private func checkPicture(time: @escaping @MainActor () -> Double, isShown: @escaping @MainActor () -> Bool) {
        pictureCheck?.cancel()
        guard !hasPicture, !acceptsSound, !isCamera, !TVOutput.shared.isOn else { return }
        let engine = engine
        pictureCheck = Task { [weak self] in
            let arrived = await PictureCheck.arrives(
                within: PictureCheck.limit(for: engine), needsTime: true, time: time, hasPicture: isShown)
            guard !Task.isCancelled, let self, let url = self.url, let arrived else { return }
            guard !arrived else {
                hasPicture = true
                Self.knownEngines[url] = engine
                if engine == .system { Self.systemFailures[Self.kind(of: url)] = nil }
                return
            }
            if engine == .system { Self.systemFailures[Self.kind(of: url), default: 0] += 1 }
            if soundTries < PictureCheck.tries, !engines.isEmpty {
                soundTries += 1
                if firstSound == nil { firstSound = engine }
            } else {
                // Hiçbiri görüntü vermedi: videonun yalnızca sesi var.
                acceptsSound = true
                guard let firstSound, firstSound != engine else { return }
                engines.insert(firstSound, at: 0)
            }
            pendingStart = pendingStart > 0 ? pendingStart : clock.time
            lastPosition = pendingStart
            hasPlayed = false
            isRecovering = false
            openNext(url)
        }
    }

    private func recover() {
        guard let url, recovery == nil else { return }
        guard losses < Self.waits.count else {
            leave()
            openLimit?.cancel()
            player.replaceCurrentItem(with: nil)
            lastPosition = max(clock.time, pendingStart)
            failure = tr("Bağlantı koptu. İnterneti kontrol edip yeniden dene.")
            return
        }
        let place = pendingStart > 0 ? pendingStart : clock.time
        let wait = Self.waits[losses]
        losses += 1
        lostAt = place
        isRecovering = true
        hasPlayed = false
        leave()
        openLimit?.cancel()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
        hasStarted = true
        pendingStart = isCamera ? 0 : place
        lastPosition = pendingStart
        recovery = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            recovery = nil
            engines.insert(engine, at: 0)
            openNext(url)
        }
    }

    /// Görüntü ilerlemiyorsa beklemeyi sayar.
    private func noteWaiting() {
        let time = embedded?.time ?? player.currentTime().seconds
        let now = time.isFinite ? time : 0
        let isResting = embedded.map { $0.phase == .paused || $0.phase == .ended }
            ?? (player.timeControlStatus == .paused && player.currentItem?.status == .readyToPlay)
        let isWaiting = now == shownTime && !isResting && !isCamera && failure == nil && !TVOutput.shared.isOn
        shownTime = now
        if self.isWaiting != isWaiting { self.isWaiting = isWaiting }
        waiting.note(isWaiting: isWaiting, bytes: arriving.latest)
        if longWait != waiting.reason { longWait = waiting.reason }
    }

    /// Hata vermeden donan video 20 saniye sonra yeniden bağlanır. Veri geliyorsa bir dakika beklenir, inen boşa gitmesin.
    private func watchClock() {
        watch?.cancel()
        watch = Task { [weak self] in
            var still = 0
            var moves = 0
            while (try? await Task.sleep(for: .seconds(1))) != nil {
                guard let self else { return }
                arriving.note(counter: NetworkCounter.received)
                noteWaiting()
                let isPaused = embedded.map { $0.phase == .paused } ?? (player.timeControlStatus == .paused)
                guard hasPlayed, !isCamera, !isPaused, !TVOutput.shared.isOn else {
                    still = 0
                    continue
                }
                let patience = arriving.isArriving ? 60 : 20
                // Kalınan yere gidiliyor.
                if pendingStart > 0 {
                    still += 1
                    if still >= patience {
                        still = 0
                        recover()
                    }
                    continue
                }
                guard let now = position else {
                    still = 0
                    continue
                }
                if now.0 != clock.time {
                    clock = (now.0, now.1)
                    still = 0
                    moves += 1
                    if moves >= 60 { losses = 0 }
                    continue
                }
                still += 1
                moves = 0
                // Sonundaki duruş kopma sayılmaz.
                if still >= patience, now.1 - now.0 > 5 {
                    still = 0
                    recover()
                }
            }
        }
    }

    /// iPhone'un oynatıcısı bazı dosyalarda hata vermeden bekler. Sıradaki oynatıcı varsa ona geçilir.
    private func limitOpening(of item: AVPlayerItem, _ url: URL) {
        openLimit?.cancel()
        guard !isCamera, !TVOutput.shared.isOn, isRecovering || !engines.isEmpty else { return }
        openLimit = Task { [weak self] in
            var second = 0
            while (try? await Task.sleep(for: .seconds(1))) != nil {
                guard let self, item === player.currentItem, !hasPlayed,
                    player.timeControlStatus != .paused || item.status == .unknown
                else { return }
                second += 1
                let isUnknown = item.status == .unknown
                // Dosyayı tanıması için bu kadar veri yeter, hazır olan dosyada görüntünün birikmesi beklenir.
                if !arriving.keepsWaiting(second: second, usual: isUnknown ? 5 : 12, plenty: isUnknown ? 12_000_000 : 40_000_000) {
                    return failed(url)
                }
            }
        }
    }

    /// Gömülü oynatıcı da yanıt gelmezse uzun bekler. İki kez süre dolduysa sunucu yavaştır, sonraki beklenir.
    private func limitOpening(of current: any EmbeddedPlayback, _ url: URL) {
        guard !isCamera, !TVOutput.shared.isOn, !isRecovering, !engines.isEmpty, openTimeouts < 2 else { return }
        openLimit = Task { [weak self, weak current] in
            let usual = 8 + PlaybackStability.filmBuffer
            var second = 0
            while true {
                guard (try? await Task.sleep(for: .seconds(1))) != nil, let self, let current, embedded === current,
                    current.phase == .opening, !hasPlayed
                else { return }
                second += 1
                if !arriving.keepsWaiting(second: second, usual: usual, plenty: 40_000_000) { break }
            }
            guard let self else { return }
            openTimeouts += 1
            // Yavaş açılan oynatıcı bozuk sayılmaz, sona alınır.
            engines.append(engine)
            openNext(url)
        }
    }

    private func openSystem(_ url: URL) {
        let item = StreamIdentity.item(url: url)
        item.setTitle(title)
        if isCamera {
            // Kameraların görüntü parçaları on saniyeliktir, ilki inince oynatılır.
            item.preferredForwardBufferDuration = 1
            item.startsOnFirstEligibleVariant = true
        }
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor [weak self] in
                guard let self, player.currentItem === item else { return }
                if status == .failed { failed(url) }
                if status == .readyToPlay, isCamera, !hasPlayed { player.playImmediately(atRate: 1) }
                if status == .readyToPlay, pendingStart > 0 {
                    let target = CMTime(seconds: pendingStart, preferredTimescale: 600)
                    // Yer bulunana kadar oynatıcı baştaki saniyeyi bildirir, o kaydedilmez.
                    _ = await player.seek(to: target)
                    if player.currentItem === item { pendingStart = 0 }
                }
            }
        }
        AudioLanguage.apply(.current, to: player)
        player.replaceCurrentItem(with: item)
        player.play()
        limitOpening(of: item, url)
    }

    private func openNext(_ url: URL) {
        leave()
        pictureCheck?.cancel()
        openLimit?.cancel()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
        guard !engines.isEmpty else {
            failure = tr("Video açılamadı. Dosya kaldırılmış olabilir veya hesabın başka bir cihazda kullanılıyor olabilir.")
            return
        }
        hasStarted = true
        arriving = ArrivingData()
        engine = engines.removeFirst()
        // Bu ikisi ilk görüntüyü hemen gösterip oynarken biriktirir. VLC hep açılıştaki tamponu kullanır, onunki uzun kalır.
        let opensFast = PlaybackStability.filmBuffer == 0 && (engine == .ksplayer || engine == .mdk)
        guard let next = engine.makeEmbedded(
            url: url, opensFast: opensFast, buffer: PlaybackStability.filmBuffer, sendsToTV: true) else { return openSystem(url) }
        var hasChosenAudio = false
        next.phaseChanged = { [weak self, weak next] phase in
            guard let self else { return }
            if phase == .playing, !hasChosenAudio, let next {
                hasChosenAudio = true
                AudioLanguage.apply(.current, to: next, item: item)
                if speed != 1 { next.speed = speed }
            }
            if phase == .playing {
                hasPlayed = true
                isRecovering = false
                openLimit?.cancel()
                checkPicture(time: { [weak next] in next?.time ?? 0 }) { [weak next] in next?.hasPicture ?? true }
            } else {
                pictureCheck?.cancel()
            }
            switch phase {
            case .failed: failed(url)
            case .ended: ended()
            case .playing where pendingStart > 0: if let next { resume(next) }
            default: break
            }
        }
        embedded = next
        next.play()
        limitOpening(of: next, url)
    }

    /// Kalınan yere gider. Uzunluk bilinmeden istenen yer boşa gider, yavaş ağda öğrenilmesi uzun sürebilir.
    /// Oraya varılana kadar `pendingStart` durur: bu sırada oynatıcı değişirse video yine oradan sürer.
    private func resume(_ next: any EmbeddedPlayback) {
        guard resuming == nil else { return }
        resuming = Task { [weak self, weak next] in
            var hasAsked = false
            var retries = 1
            var near = 0
            var moved = 0.0
            var last = 0.0
            while !Task.isCancelled {
                guard let self, let next, embedded === next, pendingStart > 0 else { return }
                let target = pendingStart
                if !hasAsked, next.length > 0 {
                    hasAsked = true
                    next.seek(to: target)
                    last = next.time
                }
                guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
                let now = next.time
                if now > last, now - last < 1 { moved += now - last }
                last = now
                near = hasAsked && abs(now - min(target, next.length)) < 10 ? near + 1 : 0
                if near >= 5 { break }
                // Oynuyor ama istenen yerde değil.
                guard moved >= 5 else { continue }
                if hasAsked, now < 30, retries > 0 {
                    retries -= 1
                    moved = 0
                    hasAsked = false
                } else if hasAsked || moved >= 20 {
                    break
                }
            }
            guard !Task.isCancelled, let self, let next, embedded === next else { return }
            pendingStart = 0
            resuming = nil
        }
    }

    /// Ekrandan çıkınca gömülü oynatıcının sunucu bağlantısı bırakılır. Diğerini kendi ekranı bırakır.
    func leave() {
        if recovery != nil {
            recovery?.cancel()
            recovery = nil
            hasStarted = false
        }
        pictureCheck?.cancel()
        resuming?.cancel()
        resuming = nil
        guard embedded != nil else { return }
        // Ekrana dönülürse video yeniden açılır.
        hasStarted = false
        embedded?.stop()
        embedded = nil
    }

    func connectionLost() {
        recover()
    }
}

private struct SystemPlayer<Overlay: View>: UIViewControllerRepresentable {
    let player: AVPlayer
    let overlay: Overlay
    let ratio: PictureRatio
    let screen: CGSize
    /// Değişince görünüm güncellenir, "Sığdır" o sırada bilinen görüntü boyutuyla yeniden seçilir.
    let showsBar: Bool
    let touched: () -> Void

    func makeCoordinator() -> TouchWatcher { TouchWatcher() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        // Çentikte ve kilit ekranında yalnızca radyo görünür.
        controller.updatesNowPlayingInfoCenter = false
        context.coordinator.touched = touched
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(TouchWatcher.tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        controller.view.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(TouchWatcher.panned))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        controller.view.addGestureRecognizer(pan)
        controller.player = player
        controller.canStartPictureInPictureAutomaticallyFromInline = LiveSettings.floatsByItself
        // Oynatıcının kendi katmanına konur, böylece tam ekranda da görünür.
        if let container = controller.contentOverlayView {
            let caption = UIHostingController(rootView: overlay)
            caption.view.backgroundColor = .clear
            caption.view.isUserInteractionEnabled = false
            caption.view.frame = container.bounds
            caption.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            controller.addChild(caption)
            container.addSubview(caption.view)
            caption.didMove(toParent: controller)
        }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        (controller.children.first { $0 is UIHostingController<Overlay> } as? UIHostingController<Overlay>)?.rootView = overlay
        context.coordinator.touched = touched
        let gravity: AVLayerVideoGravity =
            switch ratio {
            case .fit:
                // Bu oynatıcı yarı yarıya yapamaz, yalnızca esnetir.
                ratio.scale(video: player.currentItem?.presentationSize ?? .zero, screen: screen) == CGSize(width: 1, height: 1)
                    ? .resizeAspect : .resize
            case .stretch: .resize
            // Diğer oranları bu oynatıcı yapamaz.
            case .automatic, .standard, .wide, .cinema: .resizeAspect
            }
        if controller.videoGravity != gravity { controller.videoGravity = gravity }
    }

    /// Ekrandan çıkınca sunucu bağlantısını bırakır. Hesapların eşzamanlı bağlantı sınırı vardır.
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: TouchWatcher) {
        controller.player?.replaceCurrentItem(with: nil)
    }
}

/// Oynatıcının kendi düğmelerini bozmadan dokunuşları haber verir.
@MainActor
private final class TouchWatcher: NSObject, UIGestureRecognizerDelegate {
    var touched: () -> Void = {}
    /// Oynatıcının ilerleme çubuğunun yeri.
    private static let bottomSpace: CGFloat = 110
    private var start = CGPoint.zero

    @objc func tapped() { touched() }

    @objc func panned(_ pan: UIPanGestureRecognizer) {
        guard let view = pan.view else { return }
        let move = pan.translation(in: view)
        switch pan.state {
        case .began:
            let place = pan.location(in: view)
            start = CGPoint(x: place.x - move.x, y: place.y - move.y)
        case .changed:
            PlayerLevels.shared.move(from: start, by: CGSize(width: move.x, height: move.y), in: view.bounds.size, bottomSpace: Self.bottomSpace)
        case .ended, .cancelled, .failed: PlayerLevels.shared.end()
        default: break
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { !(gestureRecognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer) }

    /// Oynatıcı da sağa sola kaydırınca sarar. Kaydırma sese ayrılır, ilerleme çubuğunda ise oynatıcınınki çalışır.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool { gestureRecognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
        guard UserDefaults.standard.object(forKey: PlayerLevels.enabledKey) as? Bool ?? true else { return false }
        let (place, move) = (pan.location(in: view), pan.translation(in: view))
        return PlayerLevels.accepts(
            CGPoint(x: place.x - move.x, y: place.y - move.y), in: view.bounds.size, bottomSpace: Self.bottomSpace)
    }
}
