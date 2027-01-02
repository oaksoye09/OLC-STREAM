import MetalKit
import MetalPerformanceShaders
import Observation
import StreamCore
import UIKit
import mdk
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
    @ObservationIgnored private var plan = EnhancementPlan()
    @ObservationIgnored private var sharpener: MPSImageConvolution?
    @ObservationIgnored private var untouched: (any MTLTexture)?

    @ObservationIgnored let view = UIView()
    @ObservationIgnored private var window: FrameWindow!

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
        /// Oynatıcının kendisini tutar, ondan sonra silinmelidir.
        let frames: MDKFrames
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
        let link = PlaybackLink()
        let window = FrameWindow(setPlaying: { link.setPlaying($0) }, skip: { link.skip($0) })
        self.window = window
        link.playback = self
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        surface.backgroundColor = .black
        // Küçük pencerenin görünümü oynatıcının altında durur.
        for part in [window.screen, surface] as [UIView] {
            part.frame = view.bounds
            part.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(part)
        }
        // Çizilen kare ekrana gitmeden netleştirilebilsin.
        surface.framebufferOnly = false
        if let device, MPSSupportsMTLDevice(device) { sharpener = Self.makeSharpener(device) }
        guard let queue else { return }
        let frames = MDKFrames(feed: window.feed)
        guard let player = frames.makePlayer() else { return }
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
        core = Core(player: player, frames: frames, surface: surface)
        window.needsFrames = { [weak self] in self?.sendToWindow($0) }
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
        window.invalidate()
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
            core.frames.close()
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
    func enhance(_ plan: EnhancementPlan) {
        guard plan != self.plan, let player = core?.player else { return }
        self.plan = plan
        let factor = plan.colorStrength.factor
        player.set(effect: .Contrast, values: [plan.color.contrast * factor])
        player.set(effect: .Saturation, values: [plan.color.saturation * factor])
    }

    // MARK: - Durum

    private func readState() {
        guard let player = core?.player else { return }
        if phase == .playing { window.prepare(size: videoSize) }
        window.update(isPlaying: !isPaused, time: time, length: length)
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
        return EmbeddedTrack(id: String(index), name: name.isEmpty ? tr("Parça \(index + 1)") : name, isSelected: isSelected)
    }

    private func change(to next: EmbeddedPhase) {
        guard next != phase else { return }
        phase = next
        phaseChanged?(next)
    }

    // MARK: - Küçük pencere

    var canFloat: Bool { (phase == .playing || phase == .paused) && FrameWindow.isSupported }
    var isFloating: Bool { window.isOpen }

    func toggleFloating() {
        if isFloating { window.close() } else { Task { _ = await window.open() } }
    }

    func float() async -> Bool { await window.open() }

    private func sendToWindow(_ isOn: Bool) {
        guard let core else { return }
        core.frames.show(isOn ? FrameFeed.fitted(videoSize) : nil)
        // Pencere açıkken ekrana ayrıca çizilmez, arka planda çizmek de yasaktır.
        surface.isPaused = isOn
        surface.isHidden = isOn
    }

    // MARK: - Çizim

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        core?.player.setVideoSurfaceSize(size.width, size.height)
    }

    /// Her noktayı iki nokta ötesindeki komşularından biraz uzaklaştırır. Kare ekran boyunda olduğu için aralık geniştir.
    private static func makeSharpener(_ device: any MTLDevice) -> MPSImageConvolution {
        let edge: Float = -0.18
        let weights: [Float] = [
            0, 0, edge, 0, 0,
            0, 0, 0, 0, 0,
            edge, 0, 1 - 4 * edge, 0, edge,
            0, 0, 0, 0, 0,
            0, 0, edge, 0, 0,
        ]
        let filter = MPSImageConvolution(device: device, kernelWidth: 5, kernelHeight: 5, weights: weights)
        filter.edgeMode = .clamp
        return filter
    }

    /// Aynı doku hem okunup hem yazılamadığı için önce kopyası alınır.
    private func sharpen(_ picture: any MTLTexture, with filter: MPSImageConvolution, in buffer: any MTLCommandBuffer) {
        if untouched?.width != picture.width || untouched?.height != picture.height || untouched?.pixelFormat != picture.pixelFormat {
            let shape = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: picture.pixelFormat, width: picture.width, height: picture.height, mipmapped: false)
            shape.usage = .shaderRead
            shape.storageMode = .private
            untouched = buffer.device.makeTexture(descriptor: shape)
        }
        guard let untouched, let blit = buffer.makeBlitCommandEncoder() else { return }
        blit.copy(from: picture, to: untouched)
        blit.endEncoding()
        filter.encode(commandBuffer: buffer, sourceTexture: untouched, destinationTexture: picture)
    }

    func draw(in view: MTKView) {
        guard let player = core?.player, let drawable = view.currentDrawable, player.renderVideo() >= 0,
            let buffer = queue?.makeCommandBuffer()
        else { return }
        if plan.sharpens, let sharpener {
            sharpen(drawable.texture, with: sharpener, in: buffer)
        }
        buffer.present(drawable)
        buffer.commit()
    }
}

/// MDK'nın çözdüğü kareleri küçük pencereye verir. Swift paketi kare olayını açmadığı için oynatıcının C arayüzü kullanılır.
private final class MDKFrames: @unchecked Sendable {
    private let feed: FrameFeed
    private let lock = NSLock()
    private var api: UnsafePointer<mdkPlayerAPI>?
    private var player: swift_mdk.Player?
    private var size: (width: Int, height: Int)?
    private var isListening = false

    init(feed: FrameFeed) {
        self.feed = feed
    }

    deinit {
        player = nil
        if api != nil { mdkPlayerAPI_delete(&api) }
    }

    func makePlayer() -> swift_mdk.Player? {
        api = mdkPlayerAPI_new()
        player = api.map { swift_mdk.Player($0) }
        return player
    }

    /// `nil` kareleri durdurur.
    func show(_ size: (width: Int, height: Int)?) {
        lock.lock()
        self.size = size
        let starts = size != nil && !isListening
        if starts { isListening = true }
        lock.unlock()
        guard starts, let api else { return }
        var callback = mdkVideoCallback()
        callback.cb = { frame, _, context in
            guard let frame = frame?.pointee, let context else { return 0 }
            Unmanaged<MDKFrames>.fromOpaque(context).takeUnretainedValue().received(frame)
            return 0
        }
        callback.opaque = Unmanaged.passUnretained(self).toOpaque()
        api.pointee.onVideo(api.pointee.object, callback)
    }

    /// Oynatıcı durduktan sonra çağrılır.
    func close() {
        show(nil)
        if isListening, let api { api.pointee.onVideo(api.pointee.object, mdkVideoCallback()) }
    }

    private func received(_ frame: UnsafeMutablePointer<mdkVideoFrameAPI>) {
        lock.lock()
        let size = size
        lock.unlock()
        guard let size, let api, frame.pointee.width(frame.pointee.object, -1) > 0 else { return }
        let time = frame.pointee.timestamp(frame.pointee.object)
        let delay = time - Double(api.pointee.position(api.pointee.object)) / 1000
        guard let made = frame.pointee.to(frame.pointee.object, MDK_PixelFormat_BGRA, Int32(size.width), Int32(size.height))
        else { return }
        var picture: UnsafeMutablePointer<mdkVideoFrameAPI>? = made
        defer { if made != frame { mdkVideoFrameAPI_delete(&picture) } }
        let width = Int(made.pointee.width(made.pointee.object, 0))
        let height = Int(made.pointee.height(made.pointee.object, 0))
        guard width > 0, height > 0, let source = made.pointee.bufferData(made.pointee.object, 0) else { return }
        let line = Int(made.pointee.bytesPerLine(made.pointee.object, 0))
        // Kare gösterileceği andan önce gelir. Saat uyuşmuyorsa beklenmez.
        feed.draw(width: width, height: height, delay: (0...1).contains(delay) ? delay : 0) { address, stride in
            for row in 0..<height { memcpy(address + row * stride, source + row * line, min(line, stride)) }
            return true
        }
    }
}
