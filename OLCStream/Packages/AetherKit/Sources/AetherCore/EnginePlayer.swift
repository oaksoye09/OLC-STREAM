import AVFoundation
internal import AetherEngine
import AetherKit
import Combine
import UIKit

@objc(OLCAetherFactory)
public final class EngineFactory: NSObject, AetherFactory {
    @MainActor
    public static func make() -> (any AetherPlayer)? { EnginePlayer() }
}

@MainActor
final class EnginePlayer: AetherPlayer {
    let view: UIView
    private let engine: AetherEngine
    private let captions: CaptionLayer
    private let picture: AetherPlayerView
    private var loading: Task<Void, Never>?
    private var hasFailed = false
    private let window: PictureInPictureSession
    private var windowEvents: AnyCancellable?
    private(set) var floatError: String?

    init?() {
        guard let engine = try? AetherEngine() else { return nil }
        self.engine = engine
        window = PictureInPictureSession(engine: engine)
        picture = AetherPlayerView(frame: .zero)
        captions = CaptionLayer(frame: .zero)
        let container = UIView()
        container.backgroundColor = .black
        container.isUserInteractionEnabled = false
        for part in [picture, captions] as [UIView] {
            part.frame = container.bounds
            part.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(part)
        }
        view = container
        engine.bind(view: picture)
        windowEvents = window.events.sink { [weak self] event in
            guard case .failedToStart(let reason) = event else { return }
            Task { @MainActor [weak self] in self?.floatError = reason }
        }
    }

    func open(_ url: URL, headers: [String: String]) {
        loading = Task { [weak self, engine] in
            do {
                _ = try await engine.load(url: url, options: LoadOptions(httpHeaders: headers))
                if !Task.isCancelled { engine.play() }
            } catch {
                if !Task.isCancelled, !(error is CancellationError) { self?.hasFailed = true }
            }
        }
    }

    func play() { engine.play() }
    func pause() { engine.pause() }

    func stop() {
        loading?.cancel()
        windowEvents = nil
        window.canStartAutomaticallyFromInline = false
        window.stop()
        engine.stop(finalTeardown: true)
        engine.unbind(view: picture)
    }

    func seek(to seconds: Double) {
        Task { [engine] in await engine.seek(to: seconds) }
    }

    var canFloat: Bool { window.isPossible }
    var isFloating: Bool { window.isActive }
    func setFloatsByItself(_ value: Bool) { window.canStartAutomaticallyFromInline = value }

    func startFloating() {
        floatError = nil
        window.start()
    }

    func stopFloating() { window.stop() }

    func setMuted(_ isMuted: Bool) { engine.volume = isMuted ? 0 : 1 }
    func setRate(_ rate: Float) { engine.setRate(rate) }

    var phase: AetherPhase {
        if hasFailed { return .failed }
        switch engine.playbackPhase {
        case .playing: return engine.hasFirstFrameReadyForDisplay || engine.clock.currentTime > 0 ? .playing : .opening
        case .paused: return .paused
        case .ended: return .ended
        case .error: return .failed
        default: return .opening
        }
    }

    var time: Double { engine.clock.currentTime }
    var length: Double { engine.isLive || !engine.duration.isFinite ? 0 : max(engine.duration, 0) }

    var videoSize: CGSize {
        CGSize(
            width: Double(engine.sourceVideoWidth) * engine.sourceVideoPixelAspectRatio, height: Double(engine.sourceVideoHeight))
    }

    var codedSize: (width: Int, height: Int) { (Int(engine.sourceVideoWidth), Int(engine.sourceVideoHeight)) }
    var frameRate: Double { engine.sourceVideoFrameRate ?? 0 }
    var bitrate: Double { Double(engine.sourceVideoBitrate) }
    var videoCodec: String? { engine.sourceVideoCodecName }

    var range: String? {
        switch engine.videoFormat {
        case .sdr: nil
        case .hdr10: "HDR10"
        case .hdr10Plus: "HDR10+"
        case .dolbyVision: "Dolby Vision"
        case .hlg: "HLG"
        }
    }

    var audioTracks: [AetherTrack] { engine.audioTracks.map { track($0, selected: engine.activeAudioTrackIndex) } }
    var subtitles: [AetherTrack] { engine.subtitleTracks.map { track($0, selected: engine.activeSubtitleTrackIndex) } }

    private func track(_ info: TrackInfo, selected: Int?) -> AetherTrack {
        AetherTrack(
            id: info.id, name: info.name, language: info.language, codec: info.codec, channels: info.channels,
            isAtmos: info.isAtmos, isSelected: info.id == selected)
    }

    func selectAudio(_ id: Int) { engine.selectAudioTrack(index: id) }

    func selectSubtitle(_ id: Int?) {
        if let id { engine.selectSubtitleTrack(index: id) } else { engine.clearSubtitle() }
    }

    var systemPlayer: AVPlayer? { engine.currentAVPlayer }

    func putOverVideo(_ cover: UIView) {
        cover.frame = view.bounds
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(cover, belowSubview: captions)
    }

    /// Altyazıyı paket çizmez. Uygulama durumu her sorduğunda o anın yazısı gösterilir.
    func refreshCaptions() {
        let now = engine.sourceTime
        let cues = engine.isSubtitleActive ? engine.subtitleCues.filter { $0.startTime <= now && now < $0.endTime } : []
        let text = cues.compactMap(\.text).joined(separator: "\n")
        let images = cues.compactMap { cue -> (CGImage, CGRect)? in
            guard case .image(let image) = cue.body else { return nil }
            return (image.cgImage, image.position)
        }
        captions.show(text: text, images: images, video: videoSize)
    }
}

/// Altyazı yazısı ve disk altyazılarının resimleri.
private final class CaptionLayer: UIView {
    private let label = UILabel()
    private var pictures: [UIImageView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .white
        label.font = .systemFont(ofSize: 20, weight: .semibold)
        label.shadowColor = .black
        label.shadowOffset = CGSize(width: 1, height: 1)
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(text: String, images: [(CGImage, CGRect)], video: CGSize) {
        if label.text != text { label.text = text }
        let area = video.width > 0 && video.height > 0 ? AVMakeRect(aspectRatio: video, insideRect: bounds) : bounds
        let size = label.sizeThatFits(CGSize(width: max(area.width - 32, 0), height: .greatestFiniteMagnitude))
        label.frame = CGRect(
            x: area.midX - size.width / 2, y: area.maxY - size.height - area.height * 0.06, width: size.width, height: size.height)

        while pictures.count < images.count {
            let picture = UIImageView()
            addSubview(picture)
            pictures.append(picture)
        }
        for (index, picture) in pictures.enumerated() {
            guard index < images.count else {
                picture.image = nil
                continue
            }
            let (image, place) = images[index]
            if picture.image?.cgImage !== image { picture.image = UIImage(cgImage: image) }
            picture.frame = CGRect(
                x: area.minX + place.minX * area.width, y: area.minY + place.minY * area.height,
                width: place.width * area.width, height: place.height * area.height)
        }
    }
}
