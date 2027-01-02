import AVKit
import Observation
import StreamCore
import UIKit
import VLCKit

/// iPhone'un kendi oynatıcısının açamadığı yayınlar için VLC: HEVC taşıyan MPEG-TS, MKV, AVI ve benzerleri.
/// Görüntüyü mümkün olduğunda yine telefonun video çipi çözer.
@MainActor
@Observable
final class VLCPlayback: NSObject, EmbeddedPlayback {
    private(set) var phase = EmbeddedPhase.opening
    private(set) var time = 0.0
    private(set) var length = 0.0

    /// VLC görüntüyü bu görünümün içine çizer.
    var view: UIView { screen }
    @ObservationIgnored private let screen: VLCScreen
    @ObservationIgnored private var floatingWindow: (any VLCPictureInPictureWindowControlling)?
    private(set) var canFloat = false
    private(set) var isFloating = false
    @ObservationIgnored var phaseChanged: ((EmbeddedPhase) -> Void)?
    @ObservationIgnored private let remote: VLCRemote
    private var player: VLCMediaPlayer { remote.player }
    @ObservationIgnored private var isStopped = false
    /// Ses hiç açılmadı, sonradan açmak için yayın yeniden açılır.
    @ObservationIgnored let isSilent: Bool
    @ObservationIgnored var isMuted = false {
        didSet { player.audio?.isMuted = isMuted }
    }

    @ObservationIgnored var speed: Float = 1 {
        didSet { if phase != .opening { player.rate = speed } }
    }
    private var picture: VLCMedia.VideoTrack? { player.videoTracks.first { $0.isSelected }?.video }
    var videoSize: CGSize { picture.map { CGSize(width: Int($0.width), height: Int($0.height)) } ?? .zero }
    /// Boyut, görüntü çözülemese de bilinir, bu yüzden gösterilen karelere bakılır. Sayaç çalışmıyorsa boyut yeter.
    var hasPicture: Bool {
        guard videoSize.width > 0, let counts = player.media?.statistics else { return false }
        return counts.displayedPictures > 0 || counts.readBytes == 0
    }
    var badges: [String] {
        let audio = player.audioTracks.first { $0.isSelected }
        let sound = audio.flatMap { StreamFormat.sound(codec: $0.dolbyName, channels: Int($0.audio?.channelsNumber ?? 0)) }
        return [StreamFormat.size(videoSize), sound].compactMap { $0 }
    }

    var facts: StreamFacts {
        let video = player.videoTracks.first { $0.isSelected }
        let audio = player.audioTracks.first { $0.isSelected }
        let base = Double(picture?.frameRateDenominator ?? 0)
        return StreamFacts(
            width: Int(picture?.width ?? 0), height: Int(picture?.height ?? 0),
            frameRate: base > 0 ? Double(picture?.frameRate ?? 0) / base : 0,
            video: video.flatMap { StreamFacts.name(of: $0.codec, isLittleEndian: true) },
            audio: audio.flatMap { StreamFacts.name(of: $0.codec, isLittleEndian: true) },
            // VLC mikrosaniyedeki baytı verir.
            bitrate: Double(player.media?.statistics.demuxBitrate ?? 0) * 8_000_000)
    }

    /// `isSilent` ön izleme içindir: ses hiç açılmaz ve ekranın kararması engellenmez.
    init(url: URL, opensFast: Bool, buffer: Int, isSilent: Bool = false, caching: Int? = nil, isAudioOnly: Bool = false, renderer: VLCRendererItem? = nil) {
        self.isSilent = isSilent
        let remote = VLCRemote(player: VLCMediaPlayer())
        self.remote = remote
        // Ön izlemeler (kısa tamponla açılanlar) uygulamadan çıkınca pencereye geçmez, izlenen yayının yerini alırdı.
        screen = VLCScreen(remote: remote, floatsByItself: caching == nil && LiveSettings.floatsByItself)
        super.init()
        screen.windowReady = { [weak self] window in self?.attach(window) }
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        player.delegate = self
        player.drawable = screen
        // Oynatmadan önce verilmelidir, yoksa yayın telefonda başlar.
        if let renderer { _ = player.setRendererItem(renderer) }
        let media = VLCMedia(url: url)
        // Canlı yayında kısa tampon hızlı açılış, uzun tampon az donma demektir.
        media?.addOption(":network-caching=\(caching ?? (buffer > 0 ? buffer * 1000 : opensFast ? 1500 : 3000))")
        media?.addOption(":http-reconnect")
        if isSilent { media?.addOption(":no-audio") }
        if isAudioOnly { media?.addOption(":no-video") }
        if let userAgent = StreamIdentity.userAgent(for: url) { media?.addOption(":http-user-agent=\(userAgent)") }
        player.media = media
    }

    func play() {
        player.play()
        guard !isSilent else { return }
        // iPhone'un oynatıcısından farklı olarak VLC ekranın kararmasını kendisi engellemez.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func pause() {
        player.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        phaseChanged = nil
        if isFloating { floatingWindow?.stopPictureInPicture() }
        floatingWindow = nil
        canFloat = false
        player.delegate = nil
        player.stop()
        if !isSilent { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func attach(_ window: any VLCPictureInPictureWindowControlling) {
        guard !isStopped else { return }
        window.stateChangeEventHandler = { [weak self] isStarted in
            Task { @MainActor [weak self] in self?.isFloating = isStarted }
        }
        floatingWindow = window
        canFloat = true
    }

    /// O anki kareyi dosyaya yazar. VLC kareyi beklerken ekran takılmasın diye arka planda istenir.
    func saveFrame(to file: URL) {
        guard !isStopped else { return }
        let remote = remote
        DispatchQueue.global(qos: .utility).async {
            remote.player.saveVideoSnapshot(at: file.path, withWidth: 960, andHeight: 0)
        }
    }

    func toggleFloating() {
        if isFloating {
            floatingWindow?.stopPictureInPicture()
        } else {
            floatingWindow?.startPictureInPicture()
        }
    }

    /// VLC'nin arkasındaki iPhone penceresi. Açılıp açılamayacağı yalnızca buradan öğrenilir.
    private var systemWindow: AVPictureInPictureController? {
        (floatingWindow as? NSObject)?.value(forKey: "avPipController") as? AVPictureInPictureController
    }

    /// iPhone ilk görüntüden sonra kısa süre pencereye izin vermeyebilir. Erken istek sessizce boşa gider, bu yüzden beklenir.
    func float() async -> Bool {
        guard await waits(4, for: { self.systemWindow?.isPictureInPicturePossible == true }) else {
            FloatNotice.shared.show(
                floatingWindow == nil
                    ? tr("VLC bu yayında küçük pencere vermedi, KSPlayer deneniyor")
                    : tr("iPhone VLC penceresine izin vermedi, KSPlayer deneniyor"))
            return false
        }
        for _ in 0..<2 {
            guard !isStopped else { return false }
            floatingWindow?.invalidatePlaybackState()
            floatingWindow?.startPictureInPicture()
            if await waits(3, for: { self.isFloating || self.systemWindow?.isPictureInPictureActive == true }) { return true }
        }
        FloatNotice.shared.show(tr("VLC penceresi açılmadı, KSPlayer deneniyor"))
        return false
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !isStopped, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }

    let canEnhance = true
    // iPhone'un VLC'si netlik seçeneklerini tanımaz, verilirse kitaplık açılamaz ve uygulama kapanır.
    @ObservationIgnored private var plan = EnhancementPlan()

    /// VLC değerleri oynatıcıda tutar, görüntü sonradan gelse de uygular.
    /// Her kareyi işlemcide boyadığı için telefonu ısıtabilir, ayarda bu yazar.
    func enhance(_ plan: EnhancementPlan) {
        guard plan != self.plan, !isStopped else { return }
        self.plan = plan
        let factor = plan.colorStrength.factor
        let filter = player.adjustFilter
        if plan.color != .off {
            filter.contrast.value = NSNumber(value: 1 + plan.color.contrast * factor)
            // iPhone'da VLC'nin 1 değeri rengi biraz soldurur, değişmeyen değer 1,11'dir.
            filter.saturation.value = NSNumber(value: 1.11 * (1 + plan.color.saturation * factor))
        }
        filter.isEnabled = plan.color != .off
    }

    func seek(to seconds: Double) {
        guard length > 0 else { return }
        time = min(max(seconds, 0), length)
        player.position = time / length
    }

    var audioTracks: [EmbeddedTrack] { player.audioTracks.map(\.summary) }
    var subtitles: [EmbeddedTrack] { player.textTracks.map(\.summary) }

    func selectAudio(_ id: String) {
        player.audioTracks.first { $0.trackId == id }?.isSelectedExclusively = true
    }

    func selectSubtitle(_ id: String?) {
        if let id {
            player.textTracks.first { $0.trackId == id }?.isSelectedExclusively = true
        } else {
            player.deselectAllTextTracks()
        }
    }

    private func update(_ state: VLCMediaPlayerState) {
        guard !isStopped else { return }
        let next: EmbeddedPhase? =
            switch state {
            case .opening: .opening
            case .playing: .playing
            case .paused: .paused
            case .stopped: phase == .failed ? nil : .ended
            case .error: .failed
            default: nil
            }
        guard let next, next != phase else { return }
        phase = next
        // VLC sesi ancak yayın açılınca kurar, öncesinde verilen değer kaybolur.
        if next == .playing {
            player.audio?.isMuted = isMuted
            if speed != 1 { player.rate = speed }
        }
        floatingWindow?.invalidatePlaybackState()
        phaseChanged?(next)
    }

    private func updateTime() {
        guard !isStopped else { return }
        time = Double(player.time.intValue) / 1000
        length = Double(player.media?.length.intValue ?? 0) / 1000
    }
}

extension VLCPlayback: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        Task { @MainActor [weak self] in self?.update(newState) }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in self?.updateTime() }
    }
}

/// VLC'nin görüntüyü çizdiği ve küçük pencereyi sorduğu görünüm. VLC bunları kendi iş parçacığından çağırır.
private final class VLCScreen: UIView, VLCPictureInPictureDrawable {
    /// Oynatıcı bu görünümü sahiplenir. Güçlü bağ ikisinin de hiç silinmemesine yol açardı.
    private nonisolated(unsafe) weak var remote: VLCRemote?
    var windowReady: ((any VLCPictureInPictureWindowControlling) -> Void)?
    private nonisolated let floatsByItself: Bool

    init(remote: VLCRemote, floatsByItself: Bool) {
        self.remote = remote
        self.floatsByItself = floatsByItself
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// VLC bunu varsa sorar, yoksa pencereyi her zaman kendiliğinden açar.
    @objc nonisolated func canStartPictureInPictureAutomaticallyFromInline() -> Bool { floatsByItself }

    nonisolated func mediaController() -> (any VLCPictureInPictureMediaControlling)! { remote }

    nonisolated func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)! {
        { [weak self] window in
            nonisolated(unsafe) let window = window
            Task { @MainActor [weak self] in
                if let window { self?.windowReady?(window) }
            }
        }
    }
}

/// Küçük penceredeki düğmeler. VLC oynatıcısı her iş parçacığından kullanılabilir.
///
/// Oynatıcıya tek güçlü bağ buradadır. Silinen oynatıcı kendi iş parçacıklarının bitmesini bekler,
/// onlar da ana iş parçacığını bekleyebilir. Ana iş parçacığında silinirse uygulama kilitlenir.
private final class VLCRemote: NSObject, VLCPictureInPictureMediaControlling, @unchecked Sendable {
    private(set) var player: VLCMediaPlayer!

    init(player: VLCMediaPlayer) {
        self.player = player
    }

    deinit {
        nonisolated(unsafe) var last = player
        player = nil
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            nonisolated(unsafe) let screen = last?.drawable
            last = nil
            // Görünüm ise yalnızca ana iş parçacığında silinebilir.
            DispatchQueue.main.async { withExtendedLifetime(screen) {} }
        }
    }

    func play() { player.play() }
    func pause() { player.pause() }

    func seek(by offset: Int64, completion: (() -> Void)!) {
        let length = mediaLength()
        if length > 0 { player.position = Double(min(max(mediaTime() + offset, 0), length)) / Double(length) }
        completion?()
    }

    /// Sıfır, canlı yayın demektir. Canlı yayının birkaç saniyelik parçası uzunluk sayılırsa iPhone yayını bitmiş sanar.
    func mediaLength() -> Int64 {
        let length = Int64(player.media?.length.intValue ?? 0)
        return player.isSeekable && length > 0 && mediaTime() <= length ? length : 0
    }
    func mediaTime() -> Int64 { Int64(player.time.intValue) }
    func isMediaSeekable() -> Bool { player.isSeekable }
    func isMediaPlaying() -> Bool { player.isPlaying }
}

extension VLCMediaPlayer.Track {
    fileprivate var dolbyName: String? {
        // Dört harfli kod küçük baştan yazılır: "a52 ", "eac3", "mlpa", "dts ".
        let code = String(decoding: (0..<4).map { UInt8(truncatingIfNeeded: codec >> (8 * $0)) }, as: UTF8.self)
        switch code.trimmingCharacters(in: .whitespaces) {
        case "a52": return "Dolby Digital"
        case "eac3": return "Dolby Digital Plus"
        case "mlp", "mlpa", "trhd": return "Dolby TrueHD"
        case "dts": return "DTS"
        default: return nil
        }
    }

    fileprivate var summary: EmbeddedTrack {
        EmbeddedTrack(id: trackId, name: trackName, isSelected: isSelected)
    }
}
