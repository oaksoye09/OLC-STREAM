import MetalKit
import Observation
import StreamCore
import UIKit
import swift_mdk

/// MDK oynatıcısı. Olayları kendi iş parçacığından bildirdiği için durum düzenli aralıkla sorulur.
@MainActor
@Observable
final class MDKPlayback: NSObject, EmbeddedPlayback, MTKViewDelegate {
    private(set) var phase = EmbeddedPhase.opening
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var audioTracks: [EmbeddedTrack] = []
    private(set) var subtitles: [EmbeddedTrack] = []

    @ObservationIgnored var phaseChanged: ((EmbeddedPhase) -> Void)?
    @ObservationIgnored private let surface: MTKView
    @ObservationIgnored private let queue: (any MTLCommandQueue)?
    @ObservationIgnored private var core: Core?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var isPaused = false
    @ObservationIgnored private var isEnhanced = false

    var view: UIView { surface }

    @ObservationIgnored var isMuted = false {
        didSet { core?.player.mute = isMuted }
    }

    @ObservationIgnored var speed: Float = 1 {
        didSet { core?.player.playbackRate = speed }
    }
    private(set) var videoSize = CGSize.zero
    private(set) var badges: [String] = []
    private(set) var facts = StreamFacts()

    private struct Core: @unchecked Sendable {
        let player: swift_mdk.Player
        /// Oynatıcı görünümü sahiplenmeden kullanır, bu yüzden ondan önce silinmemelidir.
        let surface: MTKView
    }

    /// Paketin durum adları dışarıya kapalı olduğu için değerleri burada yazılıdır.
    private enum Status {
        static let loaded: Int32 = 1 << 2
        static let stalled: Int32 = 1 << 3
        static let buffering: Int32 = 1 << 4
        static let end: Int32 = 1 << 6
        static let invalid: Int32 = .min
    }

    init(url: URL, opensFast: Bool, buffer: Int) {
        let device = MTLCreateSystemDefaultDevice()
        surface = MTKView(frame: .zero, device: device)
        queue = device?.makeCommandQueue()
        super.init()
        surface.backgroundColor = .black
        surface.isUserInteractionEnabled = false
        guard let queue else { return }
        let player = swift_mdk.Player()
        player.videoDecoders = switch VideoDecoder.current {
        case .automatic: ["VT", "FFmpeg", "dav1d"]
        case .hardware: ["VT"]
        case .software: ["FFmpeg", "dav1d"]
        }
        player.setRenderTarget(surface, commandQueue: queue)
        player.setTimeout(15_000, callback: nil)
        if buffer > 0 {
            player.setBufferRange(msMin: Int64(buffer) * 1000, msMax: Int64(buffer) * 2000)
        } else if opensFast {
            player.setBufferRange(msMin: 500, msMax: 10_000)
        }
        if let userAgent = StreamIdentity.userAgent(for: url) { player.setProperty(name: "avio.user_agent", value: userAgent) }
        player.media = url.absoluteString
        core = Core(player: player, surface: surface)
        surface.delegate = self
    }

    func play() {
        guard let player = core?.player else { return change(to: .failed) }
        UIApplication.shared.isIdleTimerDisabled = true
        isPaused = false
        player.state = .Playing
        if phase == .paused { change(to: .playing) }
        guard !isPrepared else { return }
        isPrepared = true
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                readState()
            }
        }
    }

    func pause() {
        isPaused = true
        core?.player.state = .Paused
        UIApplication.shared.isIdleTimerDisabled = false
        change(to: .paused)
    }

    func stop() {
        phaseChanged = nil
        polling?.cancel()
        surface.delegate = nil
        surface.isPaused = true
        guard let core else { return }
        self.core = nil
        UIApplication.shared.isIdleTimerDisabled = false
        // Kapanış ağ bağlantısını beklediği için ana iş parçacığında yapılmaz.
        DispatchQueue.global(qos: .userInitiated).async {
            core.player.state = .Stopped
            _ = core.player.waitFor(.Stopped, timeout: 5_000)
            DispatchQueue.main.async { _ = core.surface }
        }
    }

    func seek(to seconds: Double) {
        guard length > 0, let player = core?.player else { return }
        time = min(max(seconds, 0), length)
        _ = player.seek(Int64(time * 1000), callback: nil)
    }

    func selectAudio(_ id: String) {
        guard let track = Int(id), let player = core?.player else { return }
        player.activeAudioTracks = [track]
        readTracks(player)
    }

    func selectSubtitle(_ id: String?) {
        guard let player = core?.player else { return }
        player.activeSubtitleTracks = id.flatMap { Int($0) }.map { [$0] } ?? []
        readTracks(player)
    }

    let canEnhance = true

    /// Sıfır değişiklik yok demektir.
    func enhance(_ isOn: Bool) {
        guard isOn != isEnhanced, let player = core?.player else { return }
        isEnhanced = isOn
        player.set(effect: .Contrast, values: [isOn ? 0.05 : 0])
        player.set(effect: .Saturation, values: [isOn ? 0.18 : 0])
    }

    // MARK: - Durum

    private func readState() {
        guard let player = core?.player else { return }
        let status = player.mediaStatus.rawValue
        if status & Status.invalid != 0 { return change(to: .failed) }
        if status & Status.end != 0 { return change(to: .ended) }
        guard status & Status.loaded != 0 else { return }
        if length == 0, audioTracks.isEmpty { readTracks(player) }
        time = Double(player.position) / 1000
        guard !isPaused else { return }
        let isWaiting = status & (Status.stalled | Status.buffering) != 0
        if isWaiting {
            change(to: .opening)
        } else if player.position > 0 {
            change(to: .playing)
        }
    }

    private func readTracks(_ player: swift_mdk.Player) {
        let info = player.mediaInfo
        length = max(Double(info.duration) / 1000, 0)
        audioTracks = info.audio.enumerated().map {
            track($0, $1.metadata, isSelected: player.activeAudioTracks.contains($0))
        }
        if let video = info.video.first?.codec {
            let shape = video.par > 0 ? CGFloat(video.par) : 1
            videoSize = CGSize(width: CGFloat(video.width) * shape, height: CGFloat(video.height))
            let audio = info.audio.first { player.activeAudioTracks.contains(Int($0.index)) } ?? info.audio.first
            let sound = audio.flatMap {
                StreamFormat.sound(
                    ffmpeg: $0.codec.codec ?? "", profile: Int($0.codec.profile), channels: Int($0.codec.channels))
            }
            facts = StreamFacts(
                width: Int(video.width), height: Int(video.height), frameRate: Double(video.frame_rate),
                video: video.codec.flatMap { StreamFacts.name(of: $0) },
                audio: audio?.codec.codec.flatMap { StreamFacts.name(of: $0) },
                bitrate: Double(max(info.bit_rate, video.bit_rate)))
            badges = [StreamFormat.size(videoSize), video.dovi_profile > 0 ? "Dolby Vision" : nil, sound].compactMap { $0 }
        }
        subtitles = info.subtitle.enumerated().map {
            track($0, $1.metadata, isSelected: player.activeSubtitleTracks.contains($0))
        }
    }

    private func track(_ index: Int, _ metadata: [String: String], isSelected: Bool) -> EmbeddedTrack {
        let name = [metadata["title"], metadata["language"]].compactMap { $0 }.joined(separator: " · ")
        return EmbeddedTrack(id: String(index), name: name.isEmpty ? "Parça \(index + 1)" : name, isSelected: isSelected)
    }

    private func change(to next: EmbeddedPhase) {
        guard next != phase else { return }
        phase = next
        phaseChanged?(next)
    }

    // MARK: - Çizim

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        core?.player.setVideoSurfaceSize(size.width, size.height)
    }

    func draw(in view: MTKView) {
        guard let player = core?.player, let drawable = view.currentDrawable, player.renderVideo() >= 0,
            let buffer = queue?.makeCommandBuffer()
        else { return }
        buffer.present(drawable)
        buffer.commit()
    }
}
