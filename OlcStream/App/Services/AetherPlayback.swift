import AVFoundation
import AetherKit
import MetalKit
import Observation
import StreamCore
import UIKit

/// AetherEngine: MKV gibi dosyaları iPhone'un kendi oynatıcısına uygun hale getirir,
/// böylece HDR, Dolby Vision ve Dolby Atmos olduğu gibi kalır.
@MainActor
@Observable
final class AetherPlayback: EmbeddedPlayback {
    private(set) var phase = EmbeddedPhase.opening
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var audioTracks: [EmbeddedTrack] = []
    private(set) var subtitles: [EmbeddedTrack] = []
    private(set) var videoSize = CGSize.zero
    private(set) var badges: [String] = []
    private(set) var facts = StreamFacts()

    @ObservationIgnored let view: UIView
    @ObservationIgnored var phaseChanged: ((EmbeddedPhase) -> Void)?
    @ObservationIgnored private var player: (any AetherPlayer)?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var opening = Date.now

    /// Bu süre içinde hiç açılmayan yayında sıradaki oynatıcıya geçilir.
    private static let openingLimit = 25.0

    @ObservationIgnored var isMuted = false {
        didSet { player?.setMuted(isMuted) }
    }
    @ObservationIgnored var speed: Float = 1 {
        didSet { player?.setRate(speed) }
    }

    init(url: URL) {
        self.url = url
        let player = makeAetherPlayer()
        self.player = player
        view = player?.view ?? UIView()
    }

    func play() {
        guard let player else { return change(to: .failed) }
        UIApplication.shared.isIdleTimerDisabled = true
        guard polling == nil else { return player.play() }
        opening = .now
        player.setFloatsByItself(LiveSettings.floatsByItself)
        player.open(url, headers: StreamIdentity.userAgent(for: url).map { ["User-Agent": $0] } ?? [:])
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled else { return }
                readState()
            }
        }
    }

    func pause() {
        player?.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func stop() {
        phaseChanged = nil
        polling?.cancel()
        removeCanvas()
        UIApplication.shared.isIdleTimerDisabled = false
        player?.stop()
        player = nil
    }

    func seek(to seconds: Double) {
        guard length > 0 else { return }
        time = min(max(seconds, 0), length)
        player?.seek(to: time)
    }

    func selectAudio(_ id: String) {
        if let id = Int(id) { player?.selectAudio(id) }
    }

    func selectSubtitle(_ id: String?) { player?.selectSubtitle(id.flatMap { Int($0) }) }

    // MARK: - Görüntü iyileştirme

    /// Videoyu iPhone'un oynatıcısı gösterirken ve HDR değilken çalışır.
    private(set) var canEnhance = false
    let boosts = true
    @ObservationIgnored private var plan = EnhancementPlan()
    @ObservationIgnored private var painter: EnhancedVideo.Painter?
    @ObservationIgnored private var canvas: MTKView?

    func enhance(_ plan: EnhancementPlan) {
        // Yayın durumu her okunduğunda uygulanır.
        self.plan = plan
    }

    /// AetherEngine ses değişince oynatıcısını yeniler, bu yüzden düzenli bakılır.
    private func updateCanvas() {
        let source = player?.range == nil ? player?.systemPlayer : nil
        update(\.canEnhance, source != nil && phase != .opening)
        guard plan.isOn, let source, phase != .opening else { return removeCanvas() }
        if let painter {
            painter.player = source
            painter.change(plan)
            return
        }
        let painter = EnhancedVideo.Painter(player: source)
        painter.change(plan)
        let canvas = EnhancedVideo.canvas(for: painter)
        self.painter = painter
        self.canvas = canvas
        player?.putOverVideo(canvas)
    }

    private func removeCanvas() {
        canvas?.isPaused = true
        canvas?.delegate = nil
        canvas?.removeFromSuperview()
        painter?.detach()
        canvas = nil
        painter = nil
    }

    // MARK: - Küçük pencere

    var canFloat: Bool { (phase == .playing || phase == .paused) && FrameWindow.isSupported }
    private(set) var isFloating = false

    func toggleFloating() {
        if isFloating { player?.stopFloating() } else { Task { _ = await float() } }
    }

    func float() async -> Bool {
        guard await waits(4, for: { self.player?.canFloat == true }), let player else {
            if self.player != nil { FloatNotice.shared.show(tr("iPhone bu yayında küçük pencereye izin vermedi")) }
            return false
        }
        player.startFloating()
        if await waits(3, for: { player.isFloating || player.floatError != nil }), player.isFloating { return true }
        FloatNotice.shared.show(tr("Küçük pencere açılmadı: \(player.floatError ?? tr("iPhone yanıt vermedi"))"))
        return false
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard player != nil, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }

    private func readState() {
        guard let player else { return }
        update(\.isFloating, player.isFloating)
        updateCanvas()
        player.refreshCaptions()
        time = player.time
        length = player.length
        let audio = player.audioTracks
        update(\.audioTracks, audio.enumerated().map { Self.track($0.offset, $0.element) })
        update(\.subtitles, player.subtitles.enumerated().map { Self.track($0.offset, $0.element) })
        update(\.videoSize, player.videoSize)
        let playing = audio.first(where: \.isSelected) ?? audio.first
        let sound = playing.flatMap {
            $0.isAtmos ? "Dolby Atmos" : StreamFormat.sound(ffmpeg: $0.codec, profile: -1, channels: $0.channels)
        }
        update(\.badges, [StreamFormat.size(player.videoSize), player.range, sound].compactMap { $0 })
        facts = StreamFacts(
            width: player.codedSize.width, height: player.codedSize.height, frameRate: player.frameRate,
            video: player.videoCodec.flatMap { StreamFacts.name(of: $0) }, audio: playing.flatMap { StreamFacts.name(of: $0.codec) },
            bitrate: player.bitrate)
        switch player.phase {
        case .opening:
            if !hasOpened, Date.now.timeIntervalSince(opening) > Self.openingLimit { return change(to: .failed) }
            change(to: .opening)
        case .playing:
            hasOpened = true
            change(to: .playing)
        case .paused:
            // Yayın açılırken de kısa süre durmuş görünür.
            if hasOpened { change(to: .paused) }
        case .ended: change(to: .ended)
        case .failed: change(to: .failed)
        }
    }

    /// Aynı değer yeniden yazılıp ekran boşuna çizilmesin.
    private func update<Value: Equatable>(_ path: ReferenceWritableKeyPath<AetherPlayback, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private static func track(_ index: Int, _ track: AetherTrack) -> EmbeddedTrack {
        var parts = [track.name, track.language ?? ""].filter { !$0.isEmpty }
        if track.isAtmos, !track.name.localizedCaseInsensitiveContains("atmos") { parts.append("Atmos") }
        return EmbeddedTrack(
            id: String(track.id), name: parts.isEmpty ? tr("Parça \(index + 1)") : parts.joined(separator: " · "), isSelected: track.isSelected)
    }

    private func change(to next: EmbeddedPhase) {
        guard next != phase else { return }
        phase = next
        phaseChanged?(next)
    }
}
