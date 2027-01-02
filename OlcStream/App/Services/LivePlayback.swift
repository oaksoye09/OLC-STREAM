import AVFoundation
import AVKit
import Observation
import StreamCore

/// Canlı yayın oynatıcısı. Kanal değişince aynı `AVPlayer` kullanılır, yalnızca yayın değişir.
@MainActor
@Observable
final class LivePlayback {
    enum Phase: Equatable {
        case opening
        case playing
        case paused
        case failed(String)
    }

    private(set) var phase = Phase.opening
    let player = AVPlayer()
    /// iPhone'un oynatıcısı yayını açamadığında onun yerini alır.
    private(set) var embedded: (any EmbeddedPlayback)?

    private struct Attempt {
        let engine: PlayerEngine
        let url: URL
    }

    /// Yayınları açabilmiş gömülü oynatıcılar. Uygulama açıkken aynı yayında önce o denenir.
    private static var knownEngines: [URL: PlayerEngine] = [:]

    /// Oynarken takılmış yayınlar. Uygulama açıkken hızlı açılış yerine uzun tamponla açılırlar.
    private static var stalledStreams: Set<URL> = []

    /// Açık yayının oynarken takılma anları.
    private(set) var stalls: [Date] = []

    /// iPhone'un oynatıcısındaki yayının ses ve altyazıları. Yayın başlayınca okunur.
    private var systemTracks: SystemTracks?
    var audioTracks: [EmbeddedTrack] { embedded?.audioTracks ?? systemTracks?.audio ?? [] }
    var subtitles: [EmbeddedTrack] { embedded?.subtitles ?? systemTracks?.subtitles ?? [] }

    var isMuted = false {
        didSet {
            player.isMuted = isMuted
            embedded?.isMuted = isMuted
        }
    }

    /// Televizyona gönderilebilir. Çoklu ekranda her görüntü ayrı gönderilmesin diye kapalı gelir.
    @ObservationIgnored var sendsToTV = false
    private var isOnTV: Bool { sendsToTV && TVOutput.shared.isOn }
    @ObservationIgnored private var url: URL?
    /// Aynı yayının gömülü oynatıcıların daha kolay açtığı ham hâli.
    @ObservationIgnored private var rawURL: URL?
    @ObservationIgnored private var attempts: [Attempt] = []
    @ObservationIgnored private var habitCheck: Task<Void, Never>?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var hasPlayed = false
    @ObservationIgnored private var floating: Task<Void, Never>?
    /// Açılan yayın hemen küçük pencereye geçsin mi.
    @ObservationIgnored private var floatsNext = false
    @ObservationIgnored private var videoCheck: Task<Void, Never>?
    @ObservationIgnored private var trackCheck: Task<Void, Never>?
    @ObservationIgnored private var openLimit: Task<Void, Never>?
    /// Bu yayını açmayı deneyen oynatıcılar.
    @ObservationIgnored private var started: Set<PlayerEngine> = []
    /// Görüntü vermeden yalnızca ses çalan ilk deneme. Ötekiler de görüntü vermezse ona dönülür.
    @ObservationIgnored private var firstSound: Attempt?
    @ObservationIgnored private var soundTries = 0
    /// Yayının yalnızca sesi olduğu anlaşıldı.
    @ObservationIgnored private var acceptsSound = false
    @ObservationIgnored private var openTimeouts = 0
    /// Takılan yayın bu sürede dönmezse aynı yayına yeniden bağlanılır.
    @ObservationIgnored private var stallLimit: Task<Void, Never>?
    @ObservationIgnored private var stallWatch: Task<Void, Never>?
    @ObservationIgnored private var lastOpen: ContinuousClock.Instant?
    @ObservationIgnored private var pendingOpen: Task<Void, Never>?
    @ObservationIgnored private var playerObservation: NSKeyValueObservation?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?

    init() {
        player.audiovisualBackgroundPlaybackPolicy = LiveSettings.playsInBackground ? .continuesIfPossible : .pauses
        playerObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.playerChanged() }
        }
    }

    /// Kanalı açar. Kullanıcı kanalları hızla geçiyorsa yalnızca durduğu kanala bağlanır,
    /// çünkü çoğu hesap aynı anda tek bağlantıya izin verir.
    func open(_ url: URL, raw rawURL: URL? = nil) {
        self.url = url
        self.rawURL = rawURL
        planAttempts(for: url)
        connect(after: flickDelay())
    }

    /// Adresi önce eklentiden istenen kanalı açar.
    func open(resolving address: @escaping @MainActor () async throws -> URL) {
        url = nil
        rawURL = nil
        release()
        let delay = flickDelay()
        pendingOpen = Task {
            do {
                if let delay { try await Task.sleep(for: delay) }
                let url = try await address()
                try Task.checkCancellation()
                self.url = url
                planAttempts(for: url)
                start()
            } catch {
                if !Task.isCancelled { phase = .failed(error.userMessage) }
            }
        }
    }

    private func planAttempts(for url: URL) {
        stalls = []
        let chosen = PlayerEngine(rawValue: UserDefaults.standard.string(forKey: PlayerEngine.storageKey) ?? "")
        var engines = PlayerEngine.order(chosen: chosen, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url))
        if chosen == nil, let known = Self.knownEngines[url] ?? Self.habit(of: url), let index = engines.firstIndex(of: known) {
            engines.insert(engines.remove(at: index), at: 0)
        }
        if sendsToTV { engines = PlayerEngine.orderForTV(engines, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url)) }
        let prefersHLS = UserDefaults.standard.string(forKey: LiveSettings.format) == LiveFormat.hls.rawValue
        let first = prefersHLS ? url : rawURL ?? url
        let second = prefersHLS ? rawURL ?? url : url
        attempts = engines.map { Attempt(engine: $0, url: $0 == .system ? url : first) }
        // Bazı sunucular biçimlerden birini kapatır, bazıları eski bağlantıyı geç bırakır.
        let last = engines.first { $0 != .system } ?? .system
        attempts.append(Attempt(engine: last, url: last == .system ? url : second))
        attempt = 0
        hasPlayed = false
        started = []
        (firstSound, soundTries, acceptsSound, openTimeouts) = (nil, 0, false, 0)
        floating?.cancel()
        floatsNext = false
    }

    private var opensFast: Bool {
        LiveSettings.bufferSeconds == 0 && LiveSettings.isOn(LiveSettings.opensFast, default: true) && !isWeak
    }

    /// Bu yayın daha önce oynarken takıldı.
    private var isWeak: Bool { Self.stalledStreams.contains { $0 == url } }

    /// Takılmış yayın gömülü oynatıcılarda da biraz daha biriktirerek açılır.
    private var embeddedBuffer: Int { isWeak ? max(4, LiveSettings.bufferSeconds) : LiveSettings.bufferSeconds }

    private func flickDelay() -> Duration? {
        let isFlicking = lastOpen.map { ContinuousClock.now - $0 < .milliseconds(700) } ?? false
        lastOpen = .now
        return isFlicking ? .milliseconds(300) : nil
    }

    /// Gömülü oynatıcının küçük penceresi. Açılamazsa aynı yayın, penceresi olan KSPlayer'da sürer.
    func toggleFloating() {
        guard let current = embedded else { return }
        if current.isFloating { return current.toggleFloating() }
        floating?.cancel()
        floating = Task {
            if await current.float() { return }
            guard !Task.isCancelled, embedded === current, !(current is KSPlayback),
                attempts.indices.contains(attempt)
            else { return }
            attempts.insert(Attempt(engine: .ksplayer, url: attempts[attempt].url), at: attempt)
            hasPlayed = false
            floatsNext = true
            connect(after: .milliseconds(500))
        }
    }

    func togglePause() {
        if phase == .playing {
            if let embedded { embedded.pause() } else { player.pause() }
            phase = .paused
        } else if let url {
            // Duraklatılan yayın geride kaldığı için canlı ana dönülür.
            open(url, raw: rawURL)
        }
    }

    /// Kullanıcının oynatıcıdan seçtiği ses, sonraki kanallarda da aranır.
    func chooseAudio(_ id: String) {
        trackCheck?.cancel()
        if let track = audioTracks.first(where: { $0.id == id }) { LiveTracks.rememberAudio(track.name) }
        if let embedded { embedded.selectAudio(id) } else { systemTracks?.selectAudio(id) }
    }

    /// `nil` altyazıyı kapatır.
    func chooseSubtitle(_ id: String?) {
        trackCheck?.cancel()
        LiveTracks.rememberSubtitle(id.flatMap { id in subtitles.first { $0.id == id }?.name })
        selectSubtitle(id)
    }

    private func selectSubtitle(_ id: String?) {
        if let embedded { embedded.selectSubtitle(id) } else { systemTracks?.selectSubtitle(id) }
    }

    private func applySubtitleChoice() {
        switch LiveTracks.subtitle(among: subtitles) {
        case .leave: break
        case .off: selectSubtitle(nil)
        case .track(let id): selectSubtitle(id)
        }
    }

    /// Yayın başlayınca ses ve altyazı ayarını uygular. Gömülülerde altyazılar görüntüden biraz sonra bulunur.
    private func applyTrackChoices() {
        trackCheck?.cancel()
        trackCheck = Task { [weak self] in
            if let item = self?.embedded == nil ? self?.player.currentItem : nil {
                let tracks = await SystemTracks(of: item)
                guard !Task.isCancelled, let self, embedded == nil, item === player.currentItem else { return }
                systemTracks = tracks
                applySubtitleChoice()
                return
            }
            for delay in [0.0, 2, 4] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, let embedded else { return }
                AudioLanguage.apply(.live, to: embedded)
                applySubtitleChoice()
            }
        }
    }

    /// Siyah kalan yayını denenmemiş bir oynatıcıyla açar. Hepsi denendiyse `false` döner.
    func retryWithAnother() -> Bool {
        guard attempts.indices.contains(attempt), !isOnTV, !acceptsSound, let address = rawURL ?? url,
            let next = [PlayerEngine.vlc, .ksplayer].first(where: { !started.contains($0) })
        else { return false }
        attempts.insert(Attempt(engine: next, url: address), at: attempt)
        hasPlayed = false
        connect(after: .milliseconds(500))
        return true
    }

    /// Uygulama arka plana geçti. iPhone'un oynatıcısı ayara kendisi uyar, gömülüler burada durdurulur.
    func enteredBackground() {
        embedded?.pauseInBackground()
    }

    /// Açık oynatıcının kareleri okunabiliyor mu.
    var canLook: Bool { embedded == nil || embedded is VLCPlayback || embedded is KSPlayback }

    /// Oynayan yayından bir kare. "Yayın yok" ekranı ve donmuş görüntü bundan anlaşılır.
    func look() async -> OffAirScreen.Look? {
        if let vlc = embedded as? VLCPlayback { return await OffAirScreen.look(at: vlc) }
        if let ksplayer = embedded as? KSPlayback { return await OffAirScreen.look(at: ksplayer) }
        guard embedded == nil, let item = player.currentItem else { return nil }
        return await OffAirScreen.look(at: item)
    }

    func stop() {
        floating?.cancel()
        release()
        url = nil
    }

    func streamEnded(_ item: AVPlayerItem?) {
        if item === player.currentItem { retry() }
    }

    /// Önceki yayını hemen bırakır: ekran anında tepki verir ve sunucudaki bağlantı boşalır.
    private func release() {
        pendingOpen?.cancel()
        videoCheck?.cancel()
        habitCheck?.cancel()
        openLimit?.cancel()
        stallLimit?.cancel()
        stallWatch?.cancel()
        trackCheck?.cancel()
        systemTracks = nil
        itemObservation = nil
        player.replaceCurrentItem(with: nil)
        embedded?.stop()
        embedded = nil
        phase = .opening
    }

    private func connect(after delay: Duration?) {
        release()
        guard let delay else { return start() }
        pendingOpen = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { start() }
        }
    }

    private func start() {
        guard attempts.indices.contains(attempt) else { return }
        let current = attempts[attempt]
        started.insert(current.engine)
        // Sessiz moddayken de ses gelsin.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback)
        try? audio.setActive(true)
        if let embedded = current.engine.makeEmbedded(
            url: current.url, opensFast: opensFast, buffer: embeddedBuffer, sendsToTV: sendsToTV) {
            embedded.phaseChanged = { [weak self] in self?.embeddedChanged($0) }
            embedded.isMuted = isMuted
            self.embedded = embedded
            embedded.play()
            if let vlc = embedded as? VLCPlayback, !isOnTV { watchStalls(of: vlc, isFast: !isWeak) }
            if floatsNext { (embedded as? KSPlayback)?.floatWhenPossible() }
            floatsNext = false
            limitOpening(of: embedded)
            return
        }

        let item = StreamIdentity.item(url: current.url)
        // Açılışta küçük tampon yeter. Görüntü gelince sınır kaldırılır, böylece donma artmaz.
        item.preferredForwardBufferDuration = opensFast ? 1 : Double(LiveSettings.bufferSeconds)
        item.startsOnFirstEligibleVariant = true
        itemObservation = item.observe(\.status) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.itemChanged() }
        }
        AudioLanguage.apply(.live, to: player)
        player.replaceCurrentItem(with: item)
        player.play()
        limitOpening(of: item)
    }

    /// iPhone'un oynatıcısı açamadığı yayında hata vermeden uzun süre bekleyebilir. Beklemeden sıradaki oynatıcı denenir.
    private func limitOpening(of item: AVPlayerItem) {
        guard attempts.indices.contains(attempt + 1), attempts[attempt + 1].engine != .system else { return }
        openLimit = Task { [weak self] in
            try? await Task.sleep(for: .seconds((self?.isOnTV == true ? 12 : 3) + LiveSettings.bufferSeconds))
            guard !Task.isCancelled, let self, item === player.currentItem, phase == .opening, !hasPlayed else { return }
            retry()
        }
    }

    /// Gömülü oynatıcı da yanıt gelmezse uzun bekler. İki kez süre dolduysa yayın yavaştır, sonraki beklenir.
    private func limitOpening(of current: any EmbeddedPlayback) {
        guard attempts.indices.contains(attempt + 1), openTimeouts < 2, !isOnTV else { return }
        openLimit = Task { [weak self, weak current] in
            try? await Task.sleep(for: .seconds(8 + LiveSettings.bufferSeconds))
            guard !Task.isCancelled, let self, let current, embedded === current, phase == .opening, !hasPlayed else { return }
            openTimeouts += 1
            retry()
        }
    }

    // MARK: - Hesabın alışkanlığı

    private struct Habit: Codable {
        var engine: String
        var count: Int
        /// Alışkanlığın başladığı an.
        var since: Date
    }

    // Eski kayıt elle seçilen oynatıcıyı da alışkanlık saydığı için kullanılmaz.
    private static let habitsKey = "hesapOynaticilari2"
    /// AVPlayer'ın açamadığı hesap bu süreden sonra AVPlayer ile yeniden denenir.
    private static let habitLife: TimeInterval = 24 * 3600

    /// Bir sunucunun kanalları art arda aynı gömülü oynatıcıyla açıldıysa sonrakiler doğrudan onunla başlar.
    private static func habit(of url: URL) -> PlayerEngine? {
        guard let host = url.host, let habit = habits[host], habit.count >= 2, isFresh(habit) else { return nil }
        return PlayerEngine(rawValue: habit.engine)
    }

    private static func isFresh(_ habit: Habit) -> Bool {
        habit.engine == PlayerEngine.system.rawValue || habit.since.timeIntervalSinceNow > -habitLife
    }

    /// Bu yayını iPhone'un oynatıcısı açamıyor mu. Ön izlemeler boşuna beklemeden VLC ile başlar.
    static func startsEmbedded(_ url: URL) -> Bool {
        if PlaybackSupport.needsEmbeddedPlayer(url) { return true }
        guard let known = knownEngines[url] ?? habit(of: url) else { return false }
        return known != .system
    }

    private func remember(_ engine: PlayerEngine, for url: URL) {
        // Televizyona gönderirken zorunlu olan oynatıcı alışkanlık sayılmaz.
        // Ayarlardan elle seçilen oynatıcı da sayılmaz, yoksa "Otomatik"e dönünce hep o açılırdı.
        guard !isOnTV, (UserDefaults.standard.string(forKey: PlayerEngine.storageKey) ?? "").isEmpty else { return }
        Self.knownEngines[url] = engine
        habitCheck?.cancel()
        guard engine != .system else { return Self.learn(engine, for: url) }
        // H.265 kanalı AVPlayer'ın açamaması bütün hesap için geçerli değildir. Biçim yayın başladıktan sonra belli olur.
        habitCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, self.url == url, let embedded, embedded.phase == .playing,
                let video = embedded.facts.video, video != "H.265"
            else { return }
            Self.learn(engine, for: url)
        }
    }

    private static func learn(_ engine: PlayerEngine, for url: URL) {
        guard let host = url.host else { return }
        var all = habits
        if var habit = all[host], habit.engine == engine.rawValue, isFresh(habit) {
            habit.count = min(habit.count + 1, 3)
            all[host] = habit
        } else {
            all[host] = Habit(engine: engine.rawValue, count: 1, since: .now)
        }
        habits = all
    }

    private static var habits: [String: Habit] {
        get {
            UserDefaults.standard.data(forKey: habitsKey)
                .flatMap { try? JSONDecoder().decode([String: Habit].self, from: $0) } ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: habitsKey) }
    }

    private func embeddedChanged(_ state: EmbeddedPhase) {
        switch state {
        case .opening:
            videoCheck?.cancel()
            if phase == .playing { noteStall() }
            phase = .opening
        case .paused: phase = .paused
        case .playing:
            phase = .playing
            stallLimit?.cancel()
            openLimit?.cancel()
            if !hasPlayed { applyTrackChoices() }
            hasPlayed = true
            // Bazı oynatıcılar yayın açılmadan verilen ses ayarını tutmaz.
            if isMuted { embedded?.isMuted = true }
            if let embedded { checkVideo(of: embedded) }
        case .ended, .failed: retry()
        }
    }

    /// iPhone'un oynatıcısı bazı 4K yayınlarda hata vermeden yalnızca sesi çalar.
    private func checkVideo(of item: AVPlayerItem) {
        videoCheck?.cancel()
        videoCheck = Task { [weak self] in
            let arrived = await PictureCheck.arrives(
                within: PictureCheck.limit(for: .system), needsTime: false, time: { item.currentTime().seconds },
                // AirPlay'de görüntü televizyondadır.
                hasPicture: { item.presentationSize != .zero || self?.player.isExternalPlaybackActive != false })
            guard !Task.isCancelled, let self, item === player.currentItem, let arrived else { return }
            checked(arrived, engine: .system)
        }
    }

    private func checkVideo(of current: any EmbeddedPlayback) {
        videoCheck?.cancel()
        guard attempts.indices.contains(attempt), !isOnTV else { return }
        let engine = attempts[attempt].engine
        videoCheck = Task { [weak self, weak current] in
            let arrived = await PictureCheck.arrives(
                within: PictureCheck.limit(for: engine), needsTime: false, time: { current?.time ?? 0 },
                hasPicture: { current?.hasPicture ?? true })
            guard !Task.isCancelled, let self, let current, embedded === current, let arrived else { return }
            checked(arrived, engine: engine)
        }
    }

    /// Görüntü geldiyse oynatıcı hatırlanır, gelmediyse sıradakine geçilir.
    private func checked(_ hasPicture: Bool, engine: PlayerEngine) {
        if hasPicture {
            if let url { remember(engine, for: url) }
            return
        }
        guard !acceptsSound, attempts.indices.contains(attempt) else { return }
        let current = attempts[attempt]
        if soundTries < PictureCheck.tries, attempts.indices.contains(attempt + 1), attempts[attempt + 1].engine != engine {
            soundTries += 1
            if firstSound == nil { firstSound = current }
            hasPlayed = false
            return retry()
        }
        // Hiçbiri görüntü vermedi: yayının yalnızca sesi var.
        acceptsSound = true
        guard let firstSound, firstSound.engine != engine else { return }
        attempts.insert(firstSound, at: attempt)
        hasPlayed = false
        connect(after: .milliseconds(500))
    }

    private func itemChanged() {
        switch player.currentItem?.status {
        case .readyToPlay where phase == .opening && opensFast:
            // Tamponun dolmasını beklemeden ilk görüntüyü gösterir.
            player.playImmediately(atRate: 1)
        case .failed:
            retry()
        default:
            break
        }
    }

    private func playerChanged() {
        guard let item = player.currentItem, item.status != .failed else { return }
        switch player.timeControlStatus {
        case .playing:
            phase = .playing
            if !hasPlayed { applyTrackChoices() }
            hasPlayed = true
            openLimit?.cancel()
            stallLimit?.cancel()
            item.preferredForwardBufferDuration = isWeak ? max(10, Double(LiveSettings.bufferSeconds)) : Double(LiveSettings.bufferSeconds)
            checkVideo(of: item)
        case .waitingToPlayAtSpecifiedRate where phase == .playing:
            phase = .opening
            // Yeniden başlamadan önce daha çok biriktirir, yoksa her birkaç saniyede bir takılır.
            item.preferredForwardBufferDuration = max(10, Double(LiveSettings.bufferSeconds))
            noteStall()
        case .paused where phase == .playing:
            // Telefon görüşmesi, kulaklığın çıkması gibi sistem kaynaklı duraklatma.
            phase = .paused
        default:
            break
        }
    }

    private func noteStall() {
        stalls.append(.now)
        if let url { Self.stalledStreams.insert(url) }
        // Aynı kanalı veren başka hesap varsa ekran ona daha önce geçer.
        stallLimit?.cancel()
        stallLimit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12 + LiveSettings.bufferSeconds))
            guard !Task.isCancelled, let self, phase == .opening, hasPlayed else { return }
            retry()
        }
    }

    /// VLC takıldığını haber vermez, geçen süre durunca anlaşılır.
    /// Kısa tamponla açılıp sık takılan yayın, daha çok biriktirerek yeniden açılır.
    private func watchStalls(of vlc: VLCPlayback, isFast: Bool) {
        stallWatch?.cancel()
        stallWatch = Task { [weak self, weak vlc] in
            var last = 0.0
            var moves = 0
            var still = 0
            while (try? await Task.sleep(for: .seconds(1))) != nil {
                guard let self, let vlc, embedded === vlc else { return }
                guard vlc.phase == .playing, phase != .paused else {
                    still = 0
                    continue
                }
                if vlc.time != last {
                    last = vlc.time
                    moves += 1
                    still = 0
                    if phase == .opening {
                        phase = .playing
                        stallLimit?.cancel()
                    }
                    continue
                }
                still += 1
                // Bazı yayınlar süre bildirmez, onlar izlenmez.
                guard moves >= 3, still == 3, phase == .playing else { continue }
                phase = .opening
                noteStall()
                if isFast, stalls.filter({ $0.timeIntervalSinceNow > -60 }).count >= 4 { return retry() }
            }
        }
    }

    /// Oynarken kopan yayın aynı oynatıcıyla yeniden açılır, hiç açılmayan sıradakiyle denenir.
    /// Aradaki bekleme, sunucunun eski bağlantıyı bırakması içindir.
    private func retry() {
        guard url != nil else { return }
        if hasPlayed {
            hasPlayed = false
            if phase == .playing { noteStall() }
        } else {
            attempt += 1
        }
        guard attempts.indices.contains(attempt) else {
            release()
            phase = .failed(tr("Kanal açılamadı. Kapalı olabilir veya hesabın başka bir cihazda kullanılıyor olabilir."))
            return
        }
        connect(after: .milliseconds(500))
    }
}

/// Resim içinde resim (küçük pencere).
@MainActor
@Observable
final class PictureInPicture {
    @ObservationIgnored private var controller: AVPictureInPictureController?
    /// iPhone'un oynatıcısının görüntüsünü çizen görünüm.
    @ObservationIgnored weak var screen: UIView?

    let isSupported = AVPictureInPictureController.isPictureInPictureSupported()

    func attach(to layer: AVPlayerLayer) {
        guard isSupported else { return }
        controller = AVPictureInPictureController(playerLayer: layer)
        controller?.canStartPictureInPictureAutomaticallyFromInline = LiveSettings.floatsByItself
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }
}
