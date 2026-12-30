import AVFoundation
internal import AetherEngine
import UIKit

/// AetherEngine'in uygulamaya açılan yüzü. Paketin kendi türleri dışarı çıkmaz.
@MainActor
public final class AetherPlayer {
    public enum Phase: Sendable {
        case opening, playing, paused, ended, failed
    }

    public struct Track: Sendable {
        public let id: Int
        public let name: String
        public let language: String?
        public let codec: String
        public let channels: Int
        public let isAtmos: Bool
        public let isSelected: Bool
    }

    public let view: UIView
    private let engine: AetherEngine
    private let captions: CaptionLayer
    private let picture: AetherPlayerView
    private var loading: Task<Void, Never>?
    private var hasFailed = false

    public init?() {
        guard let engine = try? AetherEngine() else { return nil }
        self.engine = engine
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
    }

    public func open(_ url: URL, headers: [String: String]) {
        loading = Task { [weak self, engine] in
            do {
                _ = try await engine.load(url: url, options: LoadOptions(httpHeaders: headers))
                if !Task.isCancelled { engine.play() }
            } catch {
                if !Task.isCancelled, !(error is CancellationError) { self?.hasFailed = true }
            }
        }
    }

    public func play() { engine.play() }
    public func pause() { engine.pause() }

    public func stop() {
        loading?.cancel()
        engine.stop(finalTeardown: true)
        engine.unbind(view: picture)
    }

    public func seek(to seconds: Double) {
        Task { [engine] in await engine.seek(to: seconds) }
    }

    public func setMuted(_ isMuted: Bool) { engine.volume = isMuted ? 0 : 1 }
    public func setRate(_ rate: Float) { engine.setRate(rate) }

    public var phase: Phase {
        if hasFailed { return .failed }
        switch engine.playbackPhase {
        case .playing: return engine.hasFirstFrameReadyForDisplay || engine.clock.currentTime > 0 ? .playing : .opening
        case .paused: return .paused
        case .ended: return .ended
        case .error: return .failed
        default: return .opening
        }
    }

    public var time: Double { engine.clock.currentTime }
    /// Canlı yayında sıfırdır.
    public var length: Double { engine.isLive || !engine.duration.isFinite ? 0 : max(engine.duration, 0) }

    /// Kare olmayan noktalar hesaba katılmış boyut.
    public var videoSize: CGSize {
        CGSize(
            width: Double(engine.sourceVideoWidth) * engine.sourceVideoPixelAspectRatio, height: Double(engine.sourceVideoHeight))
    }

    public var codedSize: (width: Int, height: Int) { (Int(engine.sourceVideoWidth), Int(engine.sourceVideoHeight)) }
    public var frameRate: Double { engine.sourceVideoFrameRate ?? 0 }
    public var bitrate: Double { Double(engine.sourceVideoBitrate) }
    public var videoCodec: String? { engine.sourceVideoCodecName }

    /// Ekrana giden parlaklık biçimi.
    public var range: String? {
        switch engine.videoFormat {
        case .sdr: nil
        case .hdr10: "HDR10"
        case .hdr10Plus: "HDR10+"
        case .dolbyVision: "Dolby Vision"
        case .hlg: "HLG"
        }
    }

    public var audioTracks: [Track] { engine.audioTracks.map { track($0, selected: engine.activeAudioTrackIndex) } }
    public var subtitles: [Track] { engine.subtitleTracks.map { track($0, selected: engine.activeSubtitleTrackIndex) } }

    private func track(_ info: TrackInfo, selected: Int?) -> Track {
        Track(
            id: info.id, name: info.name, language: info.language, codec: info.codec, channels: info.channels,
            isAtmos: info.isAtmos, isSelected: info.id == selected)
    }

    public func selectAudio(_ id: Int) { engine.selectAudioTrack(index: id) }

    public func selectSubtitle(_ id: Int?) {
        if let id { engine.selectSubtitleTrack(index: id) } else { engine.clearSubtitle() }
    }

    /// Altyazıyı paket çizmez. Uygulama durumu her sorduğunda o anın yazısı gösterilir.
    public func refreshCaptions() {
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
