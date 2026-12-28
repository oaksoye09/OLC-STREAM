import AVKit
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
        var index = first
        var misses = 0
        var isShuffled = UserDefaults.standard.bool(forKey: CardOrder.key)
        // Arka arkaya hiçbiri açılmıyorsa internet yoktur ya da yayınları iPhone'un oynatıcısı açamıyordur.
        while !Task.isCancelled, tracks.indices.contains(index), misses < min(tracks.count, 10) {
            let track = tracks[index]
            if await open(track) {
                misses = 0
                await stay()
            } else {
                misses += 1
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
        guard !Task.isCancelled else { return }
        let failed = owner
        stop()
        failedOwner = failed
    }

    /// Görüntü ve pencere gelince `true` döner.
    private func open(_ track: LockTrack) async -> Bool {
        guard let station = await track.station(), !Task.isCancelled else { return false }
        let item = StreamIdentity.item(url: station.url)
        item.preferredForwardBufferDuration = 1
        item.preferredPeakBitRate = 4_000_000
        player.isMuted = !isAudible || track.isSilent
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: 1)
        guard await waits(7, for: { item.presentationSize != .zero && item.status == .readyToPlay }, orUntil: { item.status == .failed })
        else { return false }
        if track.startsInside {
            let length = item.duration.seconds
            if length.isFinite, length > 0 { await player.seek(to: CMTime(seconds: length * 0.15, preferredTimescale: 600)) }
        }
        guard !Task.isCancelled else { return false }
        current = track.id
        guard let controller, !controller.isPictureInPictureActive else { return true }
        guard await waits(3, for: { controller.isPictureInPicturePossible }, orUntil: { false }) else { return false }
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
