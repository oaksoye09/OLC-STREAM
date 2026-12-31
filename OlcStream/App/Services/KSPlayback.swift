import AVKit
@preconcurrency import KSPlayer
import Observation
import StreamCore
import UIKit

/// Taraklanma ayarını uygular. KSPlayer süzgeci kendisi yalnızca taramalı (1080i) diye bildirilen yayına ekler.
private final class StreamOptions: KSOptions {
    private let deinterlacing = Deinterlacing.current

    override func process(assetTrack: some MediaPlayerTrack) {
        guard deinterlacing != .off else { return }
        let doubles = deinterlacing != .standard
        KSOptions.yadifMode = doubles ? 1 : 0
        super.process(assetTrack: assetTrack)
        // Elle seçildiyse, yayın taramalı olduğunu bildirmese de uygulanır. 4K ve zaten 50 kare olan yayın taramalı değildir.
        guard deinterlacing != .automatic, assetTrack.mediaType == .video, videoFilters.isEmpty,
            assetTrack.naturalSize.height <= 1088, assetTrack.nominalFrameRate <= 31
        else { return }
        // Süzgeç yalnızca yazılımla çözülen karede çalışır.
        hardwareDecode = false
        asynchronousDecompression = false
        videoFilters.append("yadif=mode=\(doubles ? 1 : 0):parity=-1:deint=0")
        if doubles { assetTrack.nominalFrameRate *= 2 }
    }
}

/// KSPlayer'ın FFmpeg oynatıcısı. Gömülü altyazıyı kendisi çizmediği için altyazı seçimi sunmaz.
@MainActor
@Observable
final class KSPlayback: EmbeddedPlayback {
    private(set) var phase = EmbeddedPhase.opening
    private(set) var time = 0.0
    private(set) var length = 0.0

    @ObservationIgnored let view = UIView()
    @ObservationIgnored var phaseChanged: ((EmbeddedPhase) -> Void)?
    @ObservationIgnored private let player: KSMEPlayer
    @ObservationIgnored private var clock: Task<Void, Never>?
    var isMuted: Bool {
        get { player.isMuted }
        set { player.isMuted = newValue }
    }
    var speed: Float {
        get { player.playbackRate }
        set { player.playbackRate = newValue }
    }
    var videoSize: CGSize { player.naturalSize }
    var hasPicture: Bool { player.videoOutput?.pixelBuffer != nil }
    /// Ekrandaki kare.
    var frame: CGImage? { player.videoOutput?.pixelBuffer?.cgImage() }
    let canEnhance = true
    let boosts = true
    let sharesFrames = true
    @ObservationIgnored private let options: KSOptions
    func showEarly(_ seconds: Double) {
        if options.videoDelay != -seconds { options.videoDelay = -seconds }
    }
    var pixels: CVPixelBuffer? { isStopped ? nil : player.videoOutput?.pixelBuffer?.cvPixelBuffer }
    var badges: [String] {
        let video = player.tracks(mediaType: .video).first { $0.isEnabled }
        let audio = player.tracks(mediaType: .audio).first { $0.isEnabled }
        let range = video?.dovi != nil ? "Dolby Vision" : video?.formatDescription.flatMap(StreamFormat.range)
        return [StreamFormat.size(videoSize), range, audio?.formatDescription.flatMap(StreamFormat.sound(of:))]
            .compactMap { $0 }
    }
    var facts: StreamFacts {
        let video = player.tracks(mediaType: .video).first { $0.isEnabled }
        let audio = player.tracks(mediaType: .audio).first { $0.isEnabled }
        func name(_ track: (any MediaPlayerTrack)?) -> String? {
            track?.formatDescription.flatMap { StreamFacts.name(of: CMFormatDescriptionGetMediaSubType($0)) }
        }
        // Canlı yayın hızını çoğu zaman yazmaz, o zaman gelen veriden ölçülür. Yalnızca sesin hızı gösterilmez.
        let written = Int(video?.bitRate ?? 0)
        let videoRate = written > 0 ? written : player.dynamicInfo?.videoBitrate ?? 0
        return StreamFacts(
            width: Int(videoSize.width), height: Int(videoSize.height), frameRate: Double(video?.nominalFrameRate ?? 0),
            video: name(video), audio: name(audio), bitrate: videoRate > 0 ? Double(videoRate + Int(audio?.bitRate ?? 0)) : 0)
    }
    @ObservationIgnored private var isPaused = false
    /// Ana ekrana dönünce küçük pencere kendiliğinden açılsın mı.
    @ObservationIgnored private let floatsByItself = LiveSettings.floatsByItself
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var floating: Task<Void, Never>?
    /// KSPlayer kendi penceresini açamazsa aynı kareler buradan gösterilir.
    @ObservationIgnored private var window: FrameWindow!
    @ObservationIgnored private var frames: Task<Void, Never>?

    init(url: URL, opensFast: Bool, buffer: Int) {
        let options = StreamOptions()
        options.hardwareDecode = VideoDecoder.current != .software
        options.isSecondOpen = opensFast
        // Hızlı açılışta ilk görüntü bunu beklemez. Yayın takılırsa sürmeden önce bu kadar birikir.
        options.preferredForwardBufferDuration = buffer > 0 ? Double(buffer) : 3
        options.canStartPictureInPictureAutomaticallyFromInline = false
        // Mikrosaniye. Yanıt vermeyen sunucuda sıradaki oynatıcıya geçilebilsin.
        options.formatContextOptions["rw_timeout"] = 15_000_000
        if let userAgent = StreamIdentity.userAgent(for: url) { options.userAgent = userAgent }
        self.options = options
        player = KSMEPlayer(url: url, options: options)
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        let link = PlaybackLink()
        window = FrameWindow(setPlaying: { link.setPlaying($0) }, skip: { link.skip($0) })
        link.playback = self
        window.screen.frame = view.bounds
        window.screen.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(window.screen)
        window.needsFrames = { [weak self] in self?.sendToWindow($0) }
        player.delegate = self
        player.contentMode = .scaleAspectFit
        if let video = player.view {
            video.frame = view.bounds
            video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(video)
        }
    }

    func play() {
        UIApplication.shared.isIdleTimerDisabled = true
        isPaused = false
        guard isPrepared else {
            isPrepared = true
            player.prepareToPlay()
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    self?.updateTime()
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
            return
        }
        player.play()
    }

    func pause() {
        isPaused = true
        player.pause()
        UIApplication.shared.isIdleTimerDisabled = false
        change(to: .paused)
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        phaseChanged = nil
        clock?.cancel()
        floating?.cancel()
        frames?.cancel()
        window.invalidate()
        if player.pipController?.isPictureInPictureActive == true {
            player.pipController?.stopPictureInPicture()
        }
        player.delegate = nil
        player.shutdown()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func seek(to seconds: Double) {
        guard length > 0 else { return }
        time = min(max(seconds, 0), length)
        let resumes = !isPaused
        // KSPlayer bunu kendi okuma iş parçacığından çağırır.
        player.seek(time: time) { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, resumes, !isStopped, !isPaused else { return }
                player.play()
            }
        }
    }

    var audioTracks: [EmbeddedTrack] {
        player.tracks(mediaType: .audio).map { track in
            EmbeddedTrack(
                id: String(track.trackID), name: track.language ?? track.name, isSelected: track.isEnabled)
        }
    }
    let subtitles: [EmbeddedTrack] = []

    func selectAudio(_ id: String) {
        guard let track = player.tracks(mediaType: .audio).first(where: { String($0.trackID) == id }) else { return }
        player.select(track: track)
    }

    func selectSubtitle(_ id: String?) {}

    var canFloat: Bool {
        (phase == .playing || phase == .paused) && AVPictureInPictureController.isPictureInPictureSupported()
    }

    func toggleFloating() {
        if isFloating {
            window.close()
            player.pipController?.stopPictureInPicture()
        } else {
            floatWhenPossible()
        }
    }

    var isFloating: Bool { window.isOpen || player.pipController?.isPictureInPictureActive == true }

    /// Önce KSPlayer'ın kendi penceresi denenir, açılmazsa kareleri biz gösteririz.
    func float() async -> Bool {
        if await opens(within: 2, { self.player.pipController?.isPictureInPicturePossible == true }) {
            player.pipController?.startPictureInPicture()
            if await opens(within: 2, { self.isFloating }) { return true }
        }
        guard !isStopped else { return false }
        window.prepare(size: videoSize, opensByItself: false)
        return await window.open()
    }

    private func opens(within seconds: Int, _ isReady: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !isStopped, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }

    private func sendToWindow(_ isOn: Bool) {
        frames?.cancel()
        guard isOn else { return }
        frames = Task { [weak self] in
            var last: CVPixelBuffer?
            while !Task.isCancelled {
                guard let self else { return }
                if let next = player.videoOutput?.pixelBuffer?.cvPixelBuffer, next !== last {
                    last = next
                    window.feed.show(next)
                }
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
    }

    /// Pencere ilk görüntüden sonra açılabilir, o yüzden kısa süre beklenir.
    func floatWhenPossible() {
        floating?.cancel()
        floating = Task { [weak self] in
            for _ in 0..<75 {
                guard !Task.isCancelled, let self, !isFloating else { return }
                if phase == .playing {
                    _ = await float()
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func updateTime() {
        time = player.currentPlaybackTime
        length = max(player.duration, 0)
        window.update(isPlaying: !isPaused, time: time, length: length)
        // Görüntünün biçimi değişince KSPlayer pencereyi yeniden kurar ve bu ayar kaybolur.
        if phase == .playing, let own = player.pipController, own.canStartPictureInPictureAutomaticallyFromInline != floatsByItself {
            own.canStartPictureInPictureAutomaticallyFromInline = floatsByItself
        }
    }

    private func change(to next: EmbeddedPhase) {
        guard !isStopped, next != phase else { return }
        phase = next
        phaseChanged?(next)
    }
}

extension KSPlayback: MediaPlayerDelegate {
    func readyToPlay(player: some MediaPlayerProtocol) {
        if !isStopped, !isPaused { player.play() }
    }

    func changeLoadState(player: some MediaPlayerProtocol) {
        guard player.playbackState == .playing else { return }
        change(to: player.loadState == .playable ? .playing : .opening)
    }

    func changeBuffering(player: some MediaPlayerProtocol, progress: Int) {}
    func playBack(player: some MediaPlayerProtocol, loopCount: Int) {}

    func finish(player: some MediaPlayerProtocol, error: Error?) {
        change(to: error == nil ? .ended : .failed)
    }
}
