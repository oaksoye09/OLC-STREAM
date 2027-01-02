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
    /// Pencere hiç açılmadı, yayınlar denenmedi bile.
    private(set) var failedBeforeStreams = false

    /// Uygulamadan çıkınca kart kendiliğinden küçük pencereye geçsin.
    static let opensItselfKey = "cikincaPencere"
    private static var opensItself: Bool { UserDefaults.standard.object(forKey: opensItselfKey) as? Bool ?? true }

    /// Uygulamadan çıkılırsa penceresi kendiliğinden açılacak kart sırası.
    private(set) var armedOwner: UUID?
    /// Pencereyi düğme değil, uygulamadan çıkmak açtı.
    private(set) var openedItself = false
    /// Hazırlanan kart pencereye geçti. Kullanıcı pencereyi hemen kapatsa da bilinir, arkasından ses başlatılmaz.
    private(set) var hasOpenedArmed = false
    /// Kullanıcı penceredeki yayında kaldı, süre dolunca sıradakine geçilmez.
    private(set) var isHeld = false

    private struct Armed {
        let tour: LockTour
        let id: String
        let owner: UUID
        let player: AVPlayer
        let view: PreviewLayer.LayerView
        let controller: AVPictureInPictureController
        let watcher: WindowWatcher
    }

    @ObservationIgnored private var armed: Armed?
    /// Karttaki, görüntüsü gelmiş ön izleme.
    @ObservationIgnored private var offered: (id: String, player: AVPlayer)?
    /// Pencereye geçen kartın görüntüsü. Kart ekrandan kalksa da pencere kapanmasın diye tutulur.
    @ObservationIgnored private var adopted: PreviewLayer.LayerView?

    /// Pencere düğmeyle açılınca bu görüntüden doğar. Sayfaların arkasında, doğrudan uygulamanın penceresinde durur.
    @ObservationIgnored let screen = PreviewLayer.LayerView()
    @ObservationIgnored private let ownPlayer = AVPlayer()
    /// Penceredeki oynatıcı: düğmeyle açılınca kendi oynatıcımız, kendiliğinden açılınca kartınki.
    @ObservationIgnored private var player: AVPlayer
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
    @ObservationIgnored private var cards = CardSection.live

    private init() {
        player = ownPlayer
        player.allowsExternalPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        screen.playerLayer.player = player
    }

    func start(_ tour: LockTour, from id: String?, owner: UUID) {
        guard isSupported else { return }
        stop()
        disarm()
        let ordered = tour.tracks()
        guard !ordered.isEmpty else { return }
        if controller == nil {
            let watcher = WindowWatcher(opened: {}, closed: { [weak self] in self?.windowClosed() }, returned: { [weak self] in self?.returned() })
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
        cards = tour.durationSection
        isHeld = CardDuration.isOff(in: cards)
        isOn = true
        tracks = ordered
        let first = ordered.firstIndex { $0.id == id } ?? 0
        touring = Task { [weak self] in
            // Kartın ön izlemesi hesabın bağlantısını bıraksın.
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            await self?.run(from: first, ordered: ordered)
        }
    }

    // MARK: - Kendiliğinden açılma

    /// Kartın görüntüsü iPhone'un oynatıcısıyla geldi. VLC ile gelenler pencereye geçemez.
    func offer(_ player: AVPlayer?, id: String) {
        offered = player.map { (id, $0) }
    }

    /// Ortadaki kartı, uygulamadan çıkılınca pencereye geçecek şekilde hazırlar.
    func arm(_ tour: LockTour, id: String, owner: UUID) {
        guard isSupported, !isOn, Self.opensItself, tour.section.isOn, let offered, offered.id == id,
            offered.player.currentItem != nil, let view = PreviewLayer.view(of: offered.player)
        else { return }
        disarm()
        let watcher = WindowWatcher(
            opened: { [weak self] in self?.adopt(owner) }, closed: { [weak self] in self?.windowClosed() },
            returned: { [weak self] in self?.returned() })
        guard let controller = AVPictureInPictureController(playerLayer: view.playerLayer) else { return }
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = watcher
        offered.player.allowsExternalPlayback = false
        offered.player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        armed = Armed(
            tour: tour, id: id, owner: owner, player: offered.player, view: view, controller: controller, watcher: watcher)
        armedOwner = owner
        hasOpenedArmed = false
    }

    /// Kart değişince veya sayfadan çıkınca çağrılır.
    func disarm(_ owner: UUID? = nil) {
        guard let armed, owner == nil || armed.owner == owner else { return }
        // Pencere açıksa bırakılmaz, yoksa iPhone onu kapatır.
        if let owner, adoptOpenWindow(owner) { return }
        armed.controller.canStartPictureInPictureAutomaticallyFromInline = false
        self.armed = nil
        armedOwner = nil
    }

    /// Bu oynatıcı pencerede, kartı ekrandan kalksa da kapatılmaz.
    func isUsing(_ player: AVPlayer) -> Bool {
        isOn && player === self.player && adopted != nil
    }

    /// iPhone'un açılış haberi gecikse de açık pencere sahiplenilir.
    /// - Returns: Kart pencerede mi, ya da pencereye geçip kapatıldı mı.
    @discardableResult
    func adoptOpenWindow(_ owner: UUID) -> Bool {
        if !isOn, let armed, armed.owner == owner, armed.controller.isPictureInPictureActive { adopt(owner) }
        return isOn || hasOpenedArmed
    }

    /// iPhone kartı pencereye aldı, sıra oradan sürer.
    private func adopt(_ owner: UUID) {
        guard let armed, armed.owner == owner, !isOn else { return }
        self.armed = nil
        armedOwner = nil
        let ordered = armed.tour.tracks()
        adopted = armed.view
        player = armed.player
        controller = armed.controller
        watcher = armed.watcher
        waiting = nil
        self.owner = owner
        isAudible = armed.tour.isAudible
        isPaused = false
        cards = armed.tour.durationSection
        isHeld = CardDuration.isOff(in: cards)
        openedItself = true
        hasOpenedArmed = true
        tracks = ordered
        current = armed.id
        isOn = true
        let first = ordered.firstIndex { $0.id == armed.id }
        touring = Task { [weak self] in await self?.run(from: first ?? 0, ordered: ordered, isOpen: true) }
    }

    /// SwiftUI kartı kaldırırken görüntüsünü uygulamanın penceresine taşır.
    func keep(_ view: PreviewLayer.LayerView) {
        guard view === adopted,
            let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first
        else { return }
        view.isUserInteractionEnabled = false
        window.insertSubview(view, at: 0)
    }

    /// Penceredeki "uygulamaya dön" düğmesi: beğenilip kalınan yayının sayfası açılır.
    private func returned() {
        guard isOn, isHeld, let item = tracks.first(where: { $0.id == current })?.item else { return }
        AppLinks.shared.destination = .item(item)
    }

    func stop() {
        guard isOn else { return }
        touring?.cancel()
        touring = nil
        isOn = false
        current = nil
        owner = nil
        tracks = []
        isHeld = false
        openedItself = false
        controller?.stopPictureInPicture()
        player.replaceCurrentItem(with: nil)
        tester.replaceCurrentItem(with: nil)
        if let adopted {
            adopted.removeFromSuperview()
            self.adopted = nil
            controller = nil
            watcher = nil
            player = ownPlayer
        }
    }

    /// Kartların hoparlör düğmesi pencerenin sesini de açar kapatır.
    func setAudible(_ isAudible: Bool) {
        self.isAudible = isAudible
        if let track = tracks.first(where: { $0.id == current }) { player.isMuted = !isAudible || track.isSilent }
    }

    /// Kartların "Geçişi durdur" düğmesi pencerede de geçerlidir.
    func setHeld(_ isHeld: Bool) { self.isHeld = isHeld }

    /// Kartın durdur düğmesi pencereyi de durdurur, sıra o kartta bekler.
    func setPaused(_ isPaused: Bool) {
        self.isPaused = isPaused
        if isPaused { player.pause() } else { player.play() }
    }

    private func windowClosed() {
        // Yeni pencere açılırken eskisinin haberi gelebilir.
        if isOn, controller?.isPictureInPictureActive != true { stop() }
    }

    /// - Parameter isOpen: İlk kart zaten pencerede oynuyor.
    private func run(from first: Int, ordered: [LockTrack], isOpen: Bool = false) async {
        if !isOpen {
            guard await showWaiting() else {
                if !Task.isCancelled { fail(beforeStreams: true) }
                return
            }
        }
        var isOpen = isOpen
        var index = first
        var misses = 0
        var skipped = 0
        var isShuffled = UserDefaults.standard.bool(forKey: CardOrder.key)
        // Arka arkaya hiçbiri açılmıyorsa internet yoktur ya da yayınları iPhone'un oynatıcısı açamıyordur.
        while !Task.isCancelled, tracks.indices.contains(index), misses < 15, misses + skipped < tracks.count {
            let track = tracks[index]
            var step = 1
            let outcome = isOpen ? .opened : await open(track)
            isOpen = false
            switch outcome {
            case .opened:
                (misses, skipped) = (0, 0)
                step = await stay(on: track)
                isHeld = CardDuration.isOff(in: cards)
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
            index = (index + step + tracks.count) % tracks.count
        }
        if !Task.isCancelled { fail() }
    }

    private func fail(beforeStreams: Bool = false) {
        let failed = owner
        failedBeforeStreams = beforeStreams
        stop()
        failedOwner = failed
    }

    private enum Outcome { case opened, unsupported, failed }

    /// Penceredeki yayın açılamazsa iPhone pencereyi kapatır. Bu yüzden arada telefondaki kısa geçiş görüntüsü oynar,
    /// sıradaki yayın görünmeyen ikinci oynatıcıda açılınca pencereye alınır.
    private func open(_ track: LockTrack) async -> Outcome {
        if OffAirScreen.isKnown(track.id) { return .unsupported }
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
        let length = trial.duration.seconds
        if !length.isFinite, await OffAirScreen.isShown(in: trial) {
            OffAirScreen.mark(track.id)
            return .unsupported
        }
        tester.pause()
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
        // Yavaş telefonda ilk istek boşa düşebilir, pencere açılana kadar birkaç kez istenir.
        for attempt in 0..<3 {
            let item = AVPlayerItem(url: url)
            waiting = item
            player.replaceCurrentItem(with: item)
            player.playImmediately(atRate: 1)
            if controller.isPictureInPictureActive { return true }
            if attempt > 0 { PreviewSound.activate() }
            if await waits(4, for: { item.status == .readyToPlay && controller.isPictureInPicturePossible }, orUntil: { item.status == .failed }) {
                controller.startPictureInPicture()
                if await waits(3, for: { controller.isPictureInPictureActive }, orUntil: { false }) { return true }
            }
            guard !Task.isCancelled else { return false }
        }
        return false
    }

    /// Süre yalnızca görüntü akarken işler. Durdurulunca sıra ilerlemez.
    /// Pencereye kendi düğmemiz konamadığı için oradaki düğmeler kullanılır: durdurup oynatınca o yayında kalınır,
    /// bir daha durdurup oynatınca sıra sürer. Sıra sürerken 10 saniye ileri sıradakine, geri öncekine geçer.
    /// - Returns: Sırada kaç kart ilerleneceği.
    private func stay(on track: LockTrack) async -> Int {
        var shown = 0
        var stalled = 0
        var wasPaused = false
        var lastTime: Double?
        var chosen = CardDuration.chosen(in: cards)
        var seconds = CardDuration.seconds(in: cards, or: 25)
        while stalled < (isHeld ? 120 : 40) {
            if chosen != CardDuration.chosen(in: cards) {
                chosen = CardDuration.chosen(in: cards)
                seconds = CardDuration.seconds(in: cards, or: 25)
            }
            let hasEnd = player.currentItem.map { $0.duration.seconds.isFinite && $0.duration.seconds > 0 } ?? false
            guard isHeld || (chosen == CardDuration.untilEnd && hasEnd) || Double(shown) < seconds * 4 else { break }
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil, let item = player.currentItem else { return 1 }
            if item.status == .failed { return 1 }
            let length = item.duration.seconds
            let time = item.currentTime().seconds
            // Canlı yayında sarma yoktur.
            if length.isFinite, length > 0 {
                if time >= length - 1 { return 1 }
                if !isHeld, let lastTime, abs(time - lastTime) > 6 {
                    // Çubuktan uzağa saran, bunu izlemek istiyordur.
                    if abs(time - lastTime) > 14 { isHeld = true } else { return time > lastTime ? 1 : -1 }
                }
                lastTime = time
            }
            switch player.timeControlStatus {
            case .playing:
                if wasPaused { isHeld.toggle() }
                wasPaused = false
                shown += 1
                stalled = 0
                if shown == 2 || shown == 14, !isHeld, !length.isFinite, await OffAirScreen.isShown(in: item) {
                    OffAirScreen.mark(track.id)
                    return 1
                }
            case .waitingToPlayAtSpecifiedRate: stalled += 1
            // Kartın kendi durdur düğmesi sayılmaz.
            case .paused: wasPaused = !isPaused
            @unknown default: break
            }
        }
        return 1
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

/// Pencere açılınca, kapanınca ve uygulamaya dönülünce haber verir.
private final class WindowWatcher: NSObject, AVPictureInPictureControllerDelegate, @unchecked Sendable {
    private let opened: @MainActor @Sendable () -> Void
    private let closed: @MainActor @Sendable () -> Void
    private let returned: @MainActor @Sendable () -> Void

    init(
        opened: @escaping @MainActor @Sendable () -> Void, closed: @escaping @MainActor @Sendable () -> Void,
        returned: @escaping @MainActor @Sendable () -> Void
    ) {
        self.opened = opened
        self.closed = closed
        self.returned = returned
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        let opened = opened
        Task { @MainActor in opened() }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        let opened = opened
        Task { @MainActor in opened() }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        let returned = returned
        Task { @MainActor in returned() }
        completionHandler(true)
    }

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
            Button(isOn ? tr("Küçük pencereyi kapat") : tr("Küçük pencerede gezsin"), systemImage: isOn ? "pip.exit" : "pip.enter") {
                if isOn { floating.stop() } else { floating.start(tour, from: current, owner: owner) }
            }
            .labelStyle(.iconOnly)
            .glassButton(isLit: isOn)
            .sensoryFeedback(.impact, trigger: isOn)
            .alert(tr("Küçük pencere açılamadı"), isPresented: Binding { floating.failedOwner == owner } set: { _ in floating.failedOwner = nil }) {
                Button(tr("Tamam")) {}
            } message: {
                Text(
                    floating.failedBeforeStreams
                        ? tr("iPhone pencereyi açmadı. Birkaç saniye sonra yeniden dene.")
                        : tr("Bu yayınlar küçük pencerede oynamıyor. Biraz sonra yeniden deneyebilirsin."))
            }
        }
    }
}
