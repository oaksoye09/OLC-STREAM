import StreamCore
import AVKit
import Accelerate
import Observation
import UIKit

/// Kendi küçük penceresi olmayan oynatıcılar için küçük pencere: oynatıcının kareleri iPhone'un penceresine verilir.
@MainActor
@Observable
final class FrameWindow {
    private(set) var isOpen = false

    /// Oynatıcının çizdiği görünümün altında durur. iPhone pencereyi bu görünümden açar.
    @ObservationIgnored let screen = FrameScreen()
    /// Kareler buraya her iş parçacığından verilebilir.
    @ObservationIgnored let feed: FrameFeed
    /// Oynatıcı `true` gelince kare vermeye başlar, `false` gelince bırakır.
    @ObservationIgnored var needsFrames: (Bool) -> Void = { _ in }
    @ObservationIgnored private let remote = FrameRemote()
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var isFeeding = false
    @ObservationIgnored private var isClosed = false

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    init(setPlaying: @escaping @MainActor @Sendable (Bool) -> Void, skip: @escaping @MainActor @Sendable (Double) -> Void) {
        feed = FrameFeed(renderer: screen.video.sampleBufferRenderer)
        remote.setPlaying = setPlaying
        remote.skip = skip
        remote.changed = { [weak self] in self?.changed(to: $0) }
        remote.failed = { [weak self] reason in
            self?.changed(to: false)
            FloatNotice.shared.show(tr("Küçük pencere açılmadı: \(reason)"))
        }
    }

    /// Görüntü gelince çağrılır. Pencere hazır bekler, uygulamadan çıkınca kendiliğinden açılabilir.
    func prepare(size: CGSize, opensByItself: Bool = true) {
        guard Self.isSupported, controller == nil, !isClosed, size.width > 0, size.height > 0 else { return }
        let size = FrameFeed.fitted(size)
        feed.showBlack(width: size.width, height: size.height)
        let made = AVPictureInPictureController(
            contentSource: .init(sampleBufferDisplayLayer: screen.video, playbackDelegate: remote))
        made.delegate = remote
        made.canStartPictureInPictureAutomaticallyFromInline = opensByItself && LiveSettings.floatsByItself
        controller = made
    }

    /// Penceredeki oynat düğmesi ve ilerleme çubuğu bu bilgiyle çizilir. Canlı yayında `length` sıfırdır.
    func update(isPlaying: Bool, time: Double, length: Double) {
        if remote.update(isPlaying: isPlaying, time: time, length: length) { controller?.invalidatePlaybackState() }
    }

    func open() async -> Bool {
        guard let controller else {
            FloatNotice.shared.show(tr("Görüntü henüz hazır değil, küçük pencere açılamadı"))
            return false
        }
        setFeeding(true)
        guard await waits(4, for: { controller.isPictureInPicturePossible }) else {
            if !isOpen { setFeeding(false) }
            if !isClosed { FloatNotice.shared.show(tr("iPhone bu yayında küçük pencereye izin vermedi")) }
            return false
        }
        controller.startPictureInPicture()
        if await waits(3, for: { isOpen || controller.isPictureInPictureActive }) { return true }
        setFeeding(false)
        return false
    }

    func close() { controller?.stopPictureInPicture() }

    /// Yayın kapandı, pencere bir daha açılmaz.
    func invalidate() {
        isClosed = true
        if controller?.isPictureInPictureActive == true { controller?.stopPictureInPicture() }
        controller?.delegate = nil
        controller = nil
        isOpen = false
        needsFrames = { _ in }
        feed.stop()
    }

    private func changed(to isOpen: Bool) {
        guard !isClosed else { return }
        self.isOpen = isOpen
        setFeeding(isOpen)
    }

    private func setFeeding(_ value: Bool) {
        guard value != isFeeding, !isClosed else { return }
        isFeeding = value
        needsFrames(value)
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !isClosed, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

/// Penceredeki düğmelerin oynatıcısı. Pencere oynatıcıdan önce kurulduğu için sonradan bağlanır.
@MainActor
final class PlaybackLink {
    weak var playback: (any EmbeddedPlayback)?

    func setPlaying(_ isPlaying: Bool) {
        if isPlaying { playback?.play() } else { playback?.pause() }
    }

    func skip(_ seconds: Double) {
        guard let playback else { return }
        playback.seek(to: playback.time + seconds)
    }
}

/// Karelerin göründüğü görünüm.
final class FrameScreen: UIView {
    override static var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var video: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }

    init() {
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false
        video.videoGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// Kareleri pencereye verir. Her iş parçacığından kullanılabilir.
final class FrameFeed: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private let lock = NSLock()
    private var pool: CVPixelBufferPool?
    private var width = 0
    private var height = 0
    private var isStopped = false

    init(renderer: AVSampleBufferVideoRenderer) {
        self.renderer = renderer
    }

    /// Küçük pencere için yeterli en büyük boyut. Tek sayılı ölçü olmaz.
    static func fitted(_ size: CGSize) -> (width: Int, height: Int) {
        let scale = min(1, 960 / max(size.width, 1), 960 / max(size.height, 1))
        return (max(Int(size.width * scale) / 2 * 2, 2), max(Int(size.height * scale) / 2 * 2, 2))
    }

    /// BGRA kare. `fill` adresi ve satır uzunluğunu alır, çizemezse `false` döner.
    func draw(width: Int, height: Int, delay: Double = 0, fill: (UnsafeMutableRawPointer, Int) -> Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard !isStopped, let buffer = makeBuffer(width: width, height: height) else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        var isDrawn = false
        if let address = CVPixelBufferGetBaseAddress(buffer) {
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            isDrawn = fill(address, stride)
            // Oynatıcılar saydamlığı boş bırakabilir, o zaman kare görünmez.
            var image = vImage_Buffer(data: address, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
            var target = image
            vImageOverwriteChannelsWithScalar_ARGB8888(255, &image, &target, 0x1, vImage_Flags(kvImageNoFlags))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        if isDrawn { send(buffer, delay: delay) }
    }

    func show(_ buffer: CVPixelBuffer) {
        lock.lock()
        defer { lock.unlock() }
        if !isStopped { send(buffer, delay: 0) }
    }

    func showBlack(width: Int, height: Int) {
        draw(width: width, height: height) { address, stride in
            memset(address, 0, stride * height)
            return true
        }
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        isStopped = true
        renderer.flush()
    }

    private func makeBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        if pool == nil || width != self.width || height != self.height {
            self.width = width
            self.height = height
            pool = nil
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height, kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
            ]
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    /// Katmanın saati telefonun saatidir, kare `delay` saniye sonra görünür.
    private func send(_ buffer: CVPixelBuffer, delay: Double) {
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        guard let format = try? CMVideoFormatDescription(imageBuffer: buffer) else { return }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        let timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: now + CMTime(seconds: delay, preferredTimescale: 90_000),
            decodeTimeStamp: .invalid)
        guard let sample = try? CMSampleBuffer(imageBuffer: buffer, formatDescription: format, sampleTiming: timing) else { return }
        if delay <= 0,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        renderer.enqueue(sample)
    }
}

/// Penceredeki düğmeler ve pencerenin durumu. iPhone bunları her iş parçacığından sorabilir.
private final class FrameRemote: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, AVPictureInPictureControllerDelegate,
    @unchecked Sendable
{
    var setPlaying: @MainActor @Sendable (Bool) -> Void = { _ in }
    var skip: @MainActor @Sendable (Double) -> Void = { _ in }
    var changed: @MainActor @Sendable (Bool) -> Void = { _ in }
    var failed: @MainActor @Sendable (String) -> Void = { _ in }

    private let lock = NSLock()
    private var isPlaying = true
    private var time = 0.0
    private var length = 0.0

    /// Pencerenin yeniden sorması gerekiyorsa `true` döner.
    func update(isPlaying: Bool, time: Double, length: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let isJump = length > 0 && abs(time - self.time) > 3
        let isChanged = isPlaying != self.isPlaying || length != self.length || isJump
        self.isPlaying = isPlaying
        self.time = time
        self.length = length
        return isChanged
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
        let setPlaying = setPlaying
        Task { @MainActor in setPlaying(playing) }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        lock.lock()
        defer { lock.unlock() }
        guard length > 0 else { return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        return CMTimeRange(
            start: now - CMTime(seconds: time, preferredTimescale: 1000), duration: CMTime(seconds: length, preferredTimescale: 1000))
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !isPlaying
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping @Sendable () -> Void
    ) {
        let skip = skip
        let seconds = skipInterval.seconds
        Task { @MainActor in skip(seconds) }
        completionHandler()
    }

    nonisolated func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
        _ controller: AVPictureInPictureController
    ) -> Bool { false }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        report(true)
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        report(true)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        report(false)
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error
    ) {
        let failed = failed
        let reason = error.localizedDescription
        Task { @MainActor in failed(reason) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }

    /// Arka plana geçerken sıra beklemesin: çizim yasağı başlamadan kareler pencereye dönmelidir.
    private nonisolated func report(_ isOpen: Bool) {
        let changed = changed
        if Thread.isMainThread {
            MainActor.assumeIsolated { changed(isOpen) }
        } else {
            Task { @MainActor in changed(isOpen) }
        }
    }
}
