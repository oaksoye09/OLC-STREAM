import AVKit
import StreamCore
import SwiftUI

struct PlayRequest: Hashable {
    let title: String
    let video: Video
    /// Dizide bu bölümden sonra gelenler.
    var upcoming: [Episode] = []

    var next: PlayRequest? {
        guard case .episode(_, let series) = video, let episode = upcoming.first else { return nil }
        return PlayRequest(
            title: episode.title, video: .episode(episode, series: series), upcoming: Array(upcoming.dropFirst()))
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
    @State private var landscape = LandscapeStart()

    init(request: PlayRequest) {
        _request = State(initialValue: request)
    }

    var body: some View {
        ZStack {
            Color.black
            if let url {
                PlayerSurface(url: url, title: request.title, start: start, subtitles: subtitles, note: note) {
                    if playsNext { playNext() }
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
        .onAppear { landscape.begin() }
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
            guard let watched = request.watched else { return }
            subtitles.reset()
            let info = await model.info(for: watched.item)
            guard !Task.isCancelled else { return }
            await subtitles.find(imdbID: info?.id, episode: watched.episode)
        }
        .navigationTitle(request.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if choices.count > 1 {
                Menu("Yayın", systemImage: "list.triangle") {
                    Picker("Yayın", selection: $url) {
                        ForEach(choices, id: \.self) { Text($0.name).tag(Optional($0.url)) }
                    }
                }
            }
            if request.watched != nil { SubtitleMenu(subtitles: subtitles) }
            if request.next != nil {
                Button("Sonraki bölüm", systemImage: "forward.end.fill") { playNext() }
            }
        }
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
        model.updateProgress {
            $0.note(watched.item, episode: watched.episode, position: position, length: length, next: next)
        }
    }
}

private struct PlayerSurface: View {
    let url: URL
    let title: String
    let start: Double
    let subtitles: OnlineSubtitles
    let note: (_ position: Double, _ length: Double) -> Void
    let ended: () -> Void
    @AppStorage(PlayerEngine.storageKey) private var engine = ""
    @State private var playback = Playback()

    var body: some View {
        ZStack {
            Color.black
            if let failure = playback.failure {
                VStack(spacing: 12) {
                    Text(failure)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("Yeniden dene") { playback.start(url, at: playback.lastPosition) }
                        .mainButton()
                }
                .padding()
            } else if let embedded = playback.embedded {
                EmbeddedScreen(playback: embedded, toggleFloating: playback.toggleFloating)
                CaptionView(subtitles: subtitles) { embedded.time }
            } else {
                SystemPlayer(player: playback.player, subtitles: subtitles)
            }
        }
        // Tam ekrana geçiş bu ekranı yeniden gösterebilir, yayın baştan başlatılmaz.
        .onAppear { if !playback.hasStarted { playback.start(url, at: start) } }
        .onChange(of: title, initial: true) { playback.title = title }
        .showsNowPlaying(
            playback.nowPlaying,
            controls: .init(toggle: playback.togglePause, seek: { playback.embedded?.seek(to: $0) }))
        .onDisappear {
            report()
            playback.leave()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            playback.embedded?.pauseInBackground()
        }
        .onChange(of: engine) { playback.start(url, at: playback.lastPosition) }
        .onChange(of: url) { playback.start(url, at: start) }
        .onChange(of: playback.endings) {
            report()
            ended()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                report()
                playback.updateNowPlaying()
            }
        }
        .toolbar {
            Menu("Oynatıcı", systemImage: "play.rectangle.on.rectangle") { EnginePicker() }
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

    private func report() {
        if let (position, length) = playback.position { note(position, length) }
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
    var title = "" {
        didSet { player.currentItem?.setTitle(title) }
    }
    /// Gömülü oynatıcının kilit ekranı bilgisi. iPhone'un oynatıcısı kendisininkini gösterir.
    private(set) var nowPlaying: NowPlaying.Info?
    /// Video her bittiğinde artar.
    private(set) var endings = 0
    @ObservationIgnored private(set) var lastPosition = 0.0
    /// Video açılınca gidilecek saniye.
    @ObservationIgnored private var pendingStart = 0.0
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?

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

    func updateNowPlaying() {
        guard let embedded else { return nowPlaying = nil }
        nowPlaying = NowPlaying.Info(
            title: title, detail: appName, isPlaying: embedded.phase == .playing,
            position: embedded.length > 0 ? embedded.time : nil, length: embedded.length > 0 ? embedded.length : nil)
    }

    func togglePause() {
        guard let embedded else { return }
        if embedded.phase == .playing { embedded.pause() } else { embedded.play() }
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
            let previous: PlayerEngine = current is VLCPlayback ? .vlc : .mdk
            pendingStart = current.time
            engines = [.ksplayer, previous] + engines
            openNext(url)
            (embedded as? KSPlayback)?.floatWhenPossible()
        }
    }

    func finish() {
        endings += 1
    }

    func start(_ url: URL, at position: Double) {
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
        engines = PlayerEngine.order(chosen: chosen, needsEmbedded: PlaybackSupport.needsEmbeddedPlayer(url))
        openNext(url)
    }

    private func openSystem(_ url: URL) {
        let item = StreamIdentity.item(url: url)
        item.setTitle(title)
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor [weak self] in
                guard let self, player.currentItem === item else { return }
                if status == .failed { openNext(url) }
                if status == .readyToPlay, pendingStart > 0 {
                    let target = CMTime(seconds: pendingStart, preferredTimescale: 600)
                    pendingStart = 0
                    _ = await player.seek(to: target)
                }
            }
        }
        AudioLanguage.apply(to: player)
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
        guard let next = engines.removeFirst().makeEmbedded(url: url) else { return openSystem(url) }
        var hasChosenAudio = false
        next.phaseChanged = { [weak self, weak next] phase in
            guard let self else { return }
            if phase == .playing, !hasChosenAudio, let next {
                hasChosenAudio = true
                AudioLanguage.apply(to: next)
            }
            switch phase {
            case .failed: openNext(url)
            case .ended: finish()
            case .playing where pendingStart > 0:
                next?.seek(to: pendingStart)
                pendingStart = 0
            default: break
            }
            updateNowPlaying()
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
        nowPlaying = nil
    }

    func connectionLost() {
        failure = "Bağlantı koptu."
    }
}

private struct SystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    let subtitles: OnlineSubtitles

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.canStartPictureInPictureAutomaticallyFromInline = LiveSettings.floatsByItself
        // Oynatıcının kendi katmanına konur, böylece tam ekranda da görünür.
        if let overlay = controller.contentOverlayView {
            let caption = UIHostingController(
                rootView: CaptionView(subtitles: subtitles) { [player] in player.currentTime().seconds })
            caption.view.backgroundColor = .clear
            caption.view.isUserInteractionEnabled = false
            caption.view.frame = overlay.bounds
            caption.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            controller.addChild(caption)
            overlay.addSubview(caption.view)
            caption.didMove(toParent: controller)
        }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    /// Ekrandan çıkınca sunucu bağlantısını bırakır. Hesapların eşzamanlı bağlantı sınırı vardır.
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.replaceCurrentItem(with: nil)
    }
}
