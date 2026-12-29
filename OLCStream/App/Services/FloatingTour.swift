import AVKit
import StreamCore
import SwiftUI

/// Kartların sırası küçük pencerede sürer: süre dolunca aynı pencerede sıradaki açılır, uygulamadan çıkınca da durmaz.
@MainActor
@Observable
final class FloatingTour {
    static let shared = FloatingTour()

    let isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    private(set) var isOn = false
    /// Penceredeki kart. Uygulamadaki kartlar da onu izler.
    private(set) var current: String?
    /// Pencereyi hangi kart sırasının açtığı.
    private(set) var owner: UUID?
    /// Penceresi açılamayan kart sırası.
    var failedOwner: UUID?

    /// Pencere bu görüntüden doğar. Sayfaların arkasında, doğrudan uygulamanın penceresinde durur.
    @ObservationIgnored let screen = PreviewLayer.LayerView()
    @ObservationIgnored private let player = AVPlayer()
    /// Sıradaki yayının açıldığı, görünmeyen oynatıcı.
    @ObservationIgnored private let tester = AVPlayer()
    /// Pencerede geçiş görüntüsü varken onun kaydı.
    @ObservationIgnored private var waiting: AVPlayerItem?
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var watcher: WindowWatcher?
    @ObservationIgnored private var touring: Task<Void, Never>?
    @ObservationIgnored private var tracks: [LockTrack] = []
    @ObservationIgnored private var isAudible = true
    @ObservationIgnored private var isPaused = false

    private init() {
        player.allowsExternalPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        screen.playerLayer.player = player
    }

    func start(_ tour: LockTour, from id: String?, owner: UUID) {
        guard isSupported else { return }
        stop()
        let ordered = tour.tracks()
        guard !ordered.isEmpty else { return }
        if controller == nil {
            let watcher = WindowWatcher { [weak self] in self?.windowClosed() }
            controller = AVPictureInPictureController(playerLayer: screen.playerLayer)
            controller?.delegate = watcher
            self.watcher = watcher
        }
        // Keşfet ayrı pencerede açılınca alttaki sayfalar kaldırılır, bu yüzden hiçbir sayfaya bağlanmaz.
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        screen.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        screen.isUserInteractionEnabled = false
        window.insertSubview(screen, at: 0)
        RadioPlayer.shared.stop()
        PreviewSound.activate()
        self.owner = owner
        isAudible = tour.isAudible
        isPaused = false
        isOn = true
        tracks = ordered
        let first = ordered.firstIndex { $0.id == id } ?? 0
        touring = Task { [weak self] in
            // Kartın ön izlemesi hesabın bağlantısını bıraksın.
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            await self?.run(from: first, ordered: ordered)
        }
    }

    func stop() {
        guard isOn else { return }
        touring?.cancel()
        touring = nil
        isOn = false
        current = nil
        owner = nil
        tracks = []
        controller?.stopPictureInPicture()
        player.replaceCurrentItem(with: nil)
        tester.replaceCurrentItem(with: nil)
    }

    /// Kartların hoparlör düğmesi pencerenin sesini de açar kapatır.
    func setAudible(_ isAudible: Bool) {
        self.isAudible = isAudible
        if let track = tracks.first(where: { $0.id == current }) { player.isMuted = !isAudible || track.isSilent }
    }

    /// Kartın durdur düğmesi pencereyi de durdurur, sıra o kartta bekler.
    func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        if isPaused { player.pause() } else { player.play() }
    }

    private func windowClosed() {
        // Yeni pencere açılırken eskisinin haberi gelebilir.
        if isOn, controller?.isPictureInPictureActive != true { stop() }
    }

    private func run(from first: Int, ordered: [LockTrack]) async {
        guard await showWaiting() else {
            if !Task.isCancelled { fail() }
            return
        }
        var index = first
        var misses = 0
        var skipped = 0
        var isShuffled = UserDefaults.standard.bool(forKey: CardOrder.key)
        // Arka arkaya hiçbiri açılmıyorsa internet yoktur ya da yayınları iPhone'un oynatıcısı açamıyordur.
        while !Task.isCancelled, tracks.indices.contains(index), misses < 15, misses + skipped < tracks.count {
            let track = tracks[index]
            switch await open(track) {
            case .opened:
                (misses, skipped) = (0, 0)
                await stay()
            case .unsupported: skipped += 1
            case .failed: misses += 1
            }
            guard !Task.isCancelled else { return }
            let shuffles = UserDefaults.standard.bool(forKey: CardOrder.key)
            if shuffles != isShuffled {
                isShuffled = shuffles
                tracks = shuffles ? ordered.shuffled() : ordered
                index = tracks.firstIndex { $0.id == track.id } ?? 0
            }
            index = (index + 1) % tracks.count
        }
        if !Task.isCancelled { fail() }
    }

    private func fail() {
        let failed = owner
        stop()
        failedOwner = failed
    }

    private enum Outcome { case opened, unsupported, failed }

    /// Penceredeki yayın açılamazsa iPhone pencereyi kapatır. Bu yüzden arada telefondaki kısa geçiş görüntüsü oynar,
    /// sıradaki yayın görünmeyen ikinci oynatıcıda açılınca pencereye alınır.
    private func open(_ track: LockTrack) async -> Outcome {
        _ = await showWaiting()
        guard !Task.isCancelled, let station = await track.station(), !Task.isCancelled else { return .failed }
        guard !PlaybackSupport.needsEmbeddedPlayer(station.url) else { return .unsupported }
        let trial = StreamIdentity.item(url: station.url)
        trial.preferredForwardBufferDuration = 1
        trial.preferredPeakBitRate = 4_000_000
        tester.isMuted = true
        tester.replaceCurrentItem(with: trial)
        tester.playImmediately(atRate: 1)
        defer { tester.replaceCurrentItem(with: nil) }
        guard await waits(8, for: { trial.presentationSize != .zero && trial.status == .readyToPlay }, orUntil: { trial.status == .failed })
        else { return .failed }
        tester.pause()
        let length = trial.duration.seconds
        // Aynı dosya bir daha baştan indirilmez.
        let item = AVPlayerItem(asset: trial.asset)
        item.preferredForwardBufferDuration = 1
        item.preferredPeakBitRate = 4_000_000
        player.isMuted = !isAudible || track.isSilent
        player.replaceCurrentItem(with: item)
        if track.startsInside, length.isFinite, length > 0 {
            await player.seek(to: CMTime(seconds: length * 0.15, preferredTimescale: 600))
            guard !Task.isCancelled else { return .failed }
        }
        if !isPaused { player.playImmediately(atRate: 1) }
        guard await waits(6, for: { item.status == .readyToPlay }, orUntil: { item.status == .failed }) else { return .failed }
        current = track.id
        return .opened
    }

    /// Geçiş görüntüsünü oynatır. İlk seferinde pencere de onunla hemen açılır.
    private func showWaiting() async -> Bool {
        guard let controller else { return false }
        if controller.isPictureInPictureActive, waiting != nil, player.currentItem === waiting { return true }
        guard let url = Bundle.main.url(forResource: "siradaki-gecis", withExtension: "mp4") else { return false }
        let item = AVPlayerItem(url: url)
        waiting = item
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: 1)
        if controller.isPictureInPictureActive { return true }
        guard await waits(3, for: { item.status == .readyToPlay && controller.isPictureInPicturePossible }, orUntil: { false }) else { return false }
        controller.startPictureInPicture()
        return await waits(3, for: { controller.isPictureInPictureActive }, orUntil: { false })
    }

    /// Süre yalnızca görüntü akarken işler. Durdurulunca sıra ilerlemez.
    private func stay() async {
        var shown = 0
        var stalled = 0
        while Double(shown) < CardDuration.seconds(or: 25) * 4, stalled < 40 {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil, let item = player.currentItem else { return }
            if item.status == .failed { return }
            let length = item.duration.seconds
            if length.isFinite, length > 0, item.currentTime().seconds >= length - 1 { return }
            switch player.timeControlStatus {
            case .playing:
                shown += 1
                stalled = 0
            case .waitingToPlayAtSpecifiedRate: stalled += 1
            default: break
            }
        }
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

/// Kullanıcı pencereyi kapatınca haber verir.
private final class WindowWatcher: NSObject, AVPictureInPictureControllerDelegate, @unchecked Sendable {
    private let closed: @MainActor @Sendable () -> Void

    init(closed: @escaping @MainActor @Sendable () -> Void) { self.closed = closed }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        let closed = closed
        Task { @MainActor in closed() }
    }
}

/// Kanal açılınca pencere yayını bırakır, çoğu hesap tek bağlantıya izin verir.
struct FloatingGuard: ViewModifier {
    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { _ in FloatingTour.shared.stop() }
    }
}

/// Kartların yanındaki küçük pencere düğmesi.
struct FloatingButton: View {
    @State private var floating = FloatingTour.shared
    let tour: LockTour
    let current: String?
    let owner: UUID

    var body: some View {
        if floating.isSupported {
            let isOn = floating.owner == owner
            Button(isOn ? "Küçük pencereyi kapat" : "Küçük pencerede gezsin", systemImage: isOn ? "pip.exit" : "pip.enter") {
                if isOn { floating.stop() } else { floating.start(tour, from: current, owner: owner) }
            }
            .labelStyle(.iconOnly)
            .glassButton(isLit: isOn)
            .sensoryFeedback(.impact, trigger: isOn)
            .alert("Küçük pencere açılamadı", isPresented: Binding { floating.failedOwner == owner } set: { _ in floating.failedOwner = nil }) {
                Button("Tamam") {}
            } message: {
                Text("Bu yayınlar küçük pencerede oynamıyor. Biraz sonra yeniden deneyebilirsin.")
            }
        }
    }
}
