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
                        Link("Sayfasında aç", destination: page).mainButton()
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
                Button("Önceki bölüm", systemImage: "backward.end.fill") { request = previous }
            }
            if request.next != nil {
                Button("Sonraki bölüm", systemImage: "forward.end.fill") { playNext() }
            }
        }
    }

    private var about: PlayingTitle {
        let episode = request.watched?.episode.map { "Sezon \($0.season), Bölüm \($0.number)" }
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
    @AppStorage(PictureEnhancement.storageKey) private var enhances = false
    @AppStorage(LiveSettings.controlSeconds) private var controlSeconds = LiveSettings.defaultControlSeconds
    @State private var screen = ScreenShape.shared
    @Environment(WeatherModel.self) private var weather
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
                    Button("Yeniden dene") { open(at: playback.lastPosition) }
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
                    if !Task.isCancelled { withAnimation { showsBar = false } }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            SkipButtons(skips: skips, playNext: playNext, position: { playback.position }, seek: playback.seek)
                .padding(.trailing, screen.isLandscape ? 60 : 20)
                .padding(.bottom, 100)
        }
        .modifier(MutedSubtitles(subtitles: subtitles))
        .onChange(of: about.item, initial: true) { playback.item = about.item }
        // Tam ekrana geçiş bu ekranı yeniden gösterebilir, yayın baştan başlatılmaz.
        .onAppear { if !playback.hasStarted { open(at: start) } }
        .onChange(of: about.title, initial: true) { playback.title = about.title }
        .onDisappear {
            report()
            playback.leave()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            playback.embedded?.pauseInBackground()
        }
        .onChange(of: engine) { open(at: playback.lastPosition) }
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
            Button(screen.isLandscape ? "Dik çevir" : "Yan çevir", systemImage: "rotate.right") {
                LivePlayerView.rotate(to: screen.isLandscape ? .portrait : .landscape)
            }
            Button("Televizyona gönder", systemImage: "tv.badge.wifi") { choosesTV = true }
            Button("Ayarlar", systemImage: "slider.horizontal.3") { showsSettings = true }
        }
        .sendsToTV(isChoosing: $choosesTV, usesEmbedded: { playback.embedded != nil }) {
            report()
            open(at: playback.lastPosition)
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
        ) { _ in
            playback.connectionLost()
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .AVPlayerItemDidPlayToEndTime)
                .receive(on: DispatchQueue.main)
        ) { notification in
            guard let item = notification.object as? AVPlayerItem, item === playback.player.currentItem else { return }
            playback.finish()
        }
    }

    private func open(at position: Double) {
        if let url { playback.start(url, at: position, prefersHDR: prefersHDR, isCamera: about.camera != nil) }
    }

    /// Altyazı ve durdurunca çıkan bilgi, iPhone'un oynatıcısının kendi katmanına konur.
    private var overlay: some View {
        ZStack {
            if enhances { EnhancedVideo(player: playback.player, ratio: ratio) }
            if let camera = about.camera, !playback.hasPlayed { CameraPoster(camera: camera) }
            // Oynatıcının kendi düğmeleri köşelerdedir. Bu katman uygulamanın ortamını almaz, hava elden verilir.
            PlacedClockWeather(usual: .top, bottomSpace: 70).environment(weather)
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

/// Canlı görüntü gelene kadar kameranın son fotoğrafı.
private struct CameraPoster: View {
    let camera: TrafficCamera

    var body: some View {
        ZStack(alignment: .bottom) {
            AsyncImage(url: camera.picture) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("Canlı görüntü geliyor")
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
    /// AVPlayer videoyu açamadığında onun yerini alır.
    private(set) var embedded: (any EmbeddedPlayback)?
    @ObservationIgnored private var engines: [PlayerEngine] = []
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var floating: Task<Void, Never>?
    private(set) var hasStarted = false
    /// Bu yayın hiç oynamaya başladı mı.
    private(set) var hasPlayed = false
    @ObservationIgnored private var isCamera = false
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
            pendingStart = current.time
            engines = [.ksplayer, previous] + engines
            openNext(url)
            (embedded as? KSPlayback)?.floatWhenPossible()
        }
    }

    func seek(to seconds: Double) {
        if let embedded { return embedded.seek(to: seconds) }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    func finish() {
        endings += 1
    }

    func start(_ url: URL, at position: Double, prefersHDR: Bool = false, isCamera: Bool = false) {
        self.isCamera = isCamera
        hasPlayed = false
        player.audiovisualBackgroundPlaybackPolicy = LiveSettings.playsInBackground ? .continuesIfPossible : .pauses
        pendingStart = position
        lastPosition = position
        hasStarted = true
        failure = nil
        self.url = url
        floating?.cancel()
        // Sessiz moddayken de ses gelsin.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback)
        try? audio.setActive(true)
        let chosen = PlayerEngine(rawValue: UserDefaults.standard.string(forKey: PlayerEngine.storageKey) ?? "")
        engines = PlayerEngine.order(chosen: chosen, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url), prefersHDR: prefersHDR)
        engines = PlayerEngine.orderForTV(engines, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url))
        openNext(url)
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
                if status == .failed { openNext(url) }
                if status == .readyToPlay, isCamera, !hasPlayed { player.playImmediately(atRate: 1) }
                if status == .readyToPlay, pendingStart > 0 {
                    let target = CMTime(seconds: pendingStart, preferredTimescale: 600)
                    pendingStart = 0
                    _ = await player.seek(to: target)
                }
            }
        }
        AudioLanguage.apply(.current, to: player)
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func openNext(_ url: URL) {
        leave()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
        guard !engines.isEmpty else {
            failure = "Video açılamadı. Dosya kaldırılmış olabilir veya hesabın başka bir cihazda kullanılıyor olabilir."
            return
        }
        hasStarted = true
        guard let next = engines.removeFirst().makeEmbedded(
            url: url, buffer: PlaybackStability.filmBuffer, sendsToTV: true) else { return openSystem(url) }
        var hasChosenAudio = false
        next.phaseChanged = { [weak self, weak next] phase in
            guard let self else { return }
            if phase == .playing, !hasChosenAudio, let next {
                hasChosenAudio = true
                AudioLanguage.apply(.current, to: next, item: item)
                if speed != 1 { next.speed = speed }
            }
            switch phase {
            case .failed: openNext(url)
            case .ended: finish()
            case .playing where pendingStart > 0:
                next?.seek(to: pendingStart)
                pendingStart = 0
            default: break
            }
        }
        embedded = next
        next.play()
    }

    /// Ekrandan çıkınca gömülü oynatıcının sunucu bağlantısı bırakılır. Diğerini kendi ekranı bırakır.
    func leave() {
        guard embedded != nil else { return }
        // Ekrana dönülürse video yeniden açılır.
        hasStarted = false
        embedded?.stop()
        embedded = nil
    }

    func connectionLost() {
        failure = "Bağlantı koptu."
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
