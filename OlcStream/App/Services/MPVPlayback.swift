import libmpv
import Observation
import StreamCore
import UIKit

/// mpv oynatıcısı. Görüntüyü mümkün olduğunda telefonun video çipi çözer.
///
/// mpv'nin görüntü iş parçacığı ana iş parçacığını bekleyebilir. Kilitlenmemek için buradaki
/// bütün komutlar eşzamansız gönderilir ve durum yalnızca olaylardan okunur.
@MainActor
@Observable
final class MPVPlayback: NSObject, EmbeddedPlayback {
    private(set) var phase = EmbeddedPhase.opening
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var audioTracks: [EmbeddedTrack] = []
    private(set) var subtitles: [EmbeddedTrack] = []

    var view: UIView { surface }
    @ObservationIgnored private let surface: MPVSurface
    @ObservationIgnored private var window: FrameWindow!
    @ObservationIgnored var phaseChanged: ((EmbeddedPhase) -> Void)?
    @ObservationIgnored private var core: Core?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isPaused = false
    @ObservationIgnored private var isHidden = false
    @ObservationIgnored private var returnsToScreen = false

    /// mpv kapanana kadar çizeri de yaşamalıdır.
    private struct Core: @unchecked Sendable {
        let handle: OpaquePointer
        let painter: MPVPainter
    }

    private enum Property: String, CaseIterable {
        case time = "time-pos"
        case duration
        case tracks = "track-list"
        case waiting = "paused-for-cache"
        case shownWidth = "dwidth"
        case shownHeight = "dheight"
        case width
        case height
        case rate = "container-fps"
        case video = "video-format"
        case audio = "audio-codec-name"
        case transfer = "video-params/gamma"

        var format: mpv_format {
            switch self {
            case .time, .duration, .rate: MPV_FORMAT_DOUBLE
            case .shownWidth, .shownHeight, .width, .height: MPV_FORMAT_INT64
            case .waiting: MPV_FORMAT_FLAG
            case .tracks, .video, .audio, .transfer: MPV_FORMAT_STRING
            }
        }
    }

    private(set) var videoSize = CGSize.zero
    private(set) var facts = StreamFacts()
    private var range: String?
    var badges: [String] { [StreamFormat.size(videoSize), range].compactMap { $0 } }

    @ObservationIgnored var isMuted = false {
        didSet { set("mute", isMuted ? "yes" : "no") }
    }
    @ObservationIgnored var speed: Float = 1 {
        didSet { set("speed", String(speed)) }
    }

    let canEnhance = true
    @ObservationIgnored private var plan = EnhancementPlan()

    /// Sıfır değişiklik yok demektir.
    func enhance(_ plan: EnhancementPlan) {
        guard plan != self.plan else { return }
        self.plan = plan
        let factor = plan.colorStrength.factor
        set("contrast", String(Int(plan.color.contrast * factor * 100)))
        set("saturation", String(Int(plan.color.saturation * factor * 100)))
        set("sharpen", plan.sharpens ? String(plan.sharpness.factor) : "0")
    }

    init(url: URL, opensFast: Bool, buffer: Int) {
        self.url = url
        let link = PlaybackLink()
        let window = FrameWindow(setPlaying: { link.setPlaying($0) }, skip: { link.skip($0) })
        self.window = window
        surface = MPVSurface(window: window.screen)
        super.init()
        link.playback = self
        window.needsFrames = { [weak self] in self?.sendToWindow($0) }
        guard let handle = mpv_create() else { return }
        var options = [
            // Bu mpv kendi penceresini kuramaz, görüntüyü uygulamanın verdiği yüzeye çizer.
            "vo": "libmpv", // Kopyasız yol 10 bitlik görüntüde düz mavi ekran verir: OpenGL ES bu biçimi almaz.
            "hwdec": VideoDecoder.current == .software ? "no" : "auto-copy-safe",
            "video-rotate": "no", "profile": "fast", "network-timeout": "15", "load-scripts": "no", "osc": "no",
        ]
        if VideoDecoder.current == .hardware { options["hwdec-software-fallback"] = "no" }
        if opensFast {
            // Biçim tanıma süresini kısaltır (saniye).
            options["demuxer-lavf-analyzeduration"] = "1"
        }
        // Takılan yayın sürmeden önce bu kadar saniye birikir.
        options["cache-pause-wait"] = "3"
        if buffer > 0 {
            options["cache"] = "yes"
            options["cache-pause-initial"] = "yes"
            options["cache-pause-wait"] = String(buffer)
        }
        if let userAgent = StreamIdentity.userAgent(for: url) { options["user-agent"] = userAgent }
        #if DEBUG
        // Derleme makinesindeki denemede açılmama nedeni buradan okunur.
        options["log-file"] = URL.documentsDirectory.appending(path: "mpv.log").path
        #endif
        for (name, value) in options { mpv_set_option_string(handle, name, value) }
        guard mpv_initialize(handle) >= 0 else {
            mpv_destroy(handle)
            return
        }
        // Dosya açılmadan önce hazır olmalı, yoksa mpv yalnızca sesi oynatır.
        guard surface.painter.open(handle) else {
            mpv_terminate_destroy(handle)
            return
        }
        for property in Property.allCases { mpv_observe_property(handle, 0, property.rawValue, property.format) }
        core = Core(handle: handle, painter: surface.painter)

        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(hideVideo), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(
            self, selector: #selector(showVideo), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    func play() {
        guard core != nil else { return change(to: .failed) }
        UIApplication.shared.isIdleTimerDisabled = true
        if isLoaded {
            isPaused = false
            set("pause", "no")
            if phase == .paused { change(to: .playing) }
            return
        }
        isLoaded = true
        command("loadfile", url.absoluteString)
        events = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                readEvents()
                if phase == .playing { window.prepare(size: videoSize) }
                window.update(isPlaying: !isPaused, time: time, length: length)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func pause() {
        isPaused = true
        set("pause", "yes")
        UIApplication.shared.isIdleTimerDisabled = false
        change(to: .paused)
    }

    func stop() {
        phaseChanged = nil
        window.invalidate()
        events?.cancel()
        NotificationCenter.default.removeObserver(self)
        guard let core else { return }
        self.core = nil
        UIApplication.shared.isIdleTimerDisabled = false
        // Kapanış, görüntü iş parçacığının bitmesini beklediği için ana iş parçacığında yapılmaz.
        DispatchQueue.global(qos: .userInitiated).async {
            core.painter.close()
            mpv_terminate_destroy(core.handle)
        }
    }

    func seek(to seconds: Double) {
        guard length > 0 else { return }
        time = min(max(seconds, 0), length)
        command("seek", String(time), "absolute")
    }

    func selectAudio(_ id: String) { set("aid", id) }
    func selectSubtitle(_ id: String?) { set("sid", id ?? "no") }

    /// Uygulama arkadayken ekrana çizmek yasaktır, ses sürer.
    @objc private func hideVideo() {
        // Pencereye geçiş sürüyorsa bitmesi de burada beklenir.
        core?.painter.setActive(false)
        guard !window.isOpen else { return }
        isHidden = true
        set("vid", "no")
    }

    @objc private func showVideo() {
        core?.painter.setActive(true)
        guard isHidden else { return }
        isHidden = false
        if returnsToScreen {
            returnsToScreen = false
            return sendToWindow(false)
        }
        set("vid", "auto")
    }

    // MARK: - Küçük pencere

    var canFloat: Bool { (phase == .playing || phase == .paused) && FrameWindow.isSupported }
    var isFloating: Bool { window.isOpen }

    func toggleFloating() {
        if isFloating { window.close() } else { Task { _ = await window.open() } }
    }

    func float() async -> Bool { await window.open() }

    /// Çizer değişirken mpv görüntüyü kapatır, sonra aynı parça yeniden açılır.
    private func sendToWindow(_ isOn: Bool) {
        guard let core else { return }
        if !isOn, UIApplication.shared.applicationState == .background {
            // Arka planda ekrana çizilemez, dönüş uygulama açılınca yapılır.
            isHidden = true
            returnsToScreen = true
            return set("vid", "no")
        }
        let size = FrameFeed.fitted(videoSize)
        surface.showsWindow(isOn)
        set("vid", "no")
        core.painter.send(to: isOn ? window.feed : nil, width: size.width, height: size.height) {
            Task { @MainActor [weak self] in self?.set("vid", "auto") }
        }
    }

    // MARK: - mpv

    private func command(_ words: String...) {
        guard let core else { return }
        let copies = words.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        var arguments = copies.map { UnsafePointer<CChar>($0) } + [nil]
        mpv_command_async(core.handle, 0, &arguments)
    }

    private func set(_ property: String, _ value: String) {
        command("set", property, value)
    }

    private func readEvents() {
        while let core, let event = mpv_wait_event(core.handle, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
            switch event.event_id {
            case MPV_EVENT_PLAYBACK_RESTART:
                if !isPaused { change(to: .playing) }
            case MPV_EVENT_END_FILE:
                let end = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                change(to: end?.reason == MPV_END_FILE_REASON_ERROR ? .failed : .ended)
            case MPV_EVENT_SHUTDOWN:
                return change(to: .failed)
            case MPV_EVENT_PROPERTY_CHANGE:
                if let property = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee {
                    read(property)
                }
            default:
                break
            }
        }
    }

    private func read(_ property: mpv_event_property) {
        // Değer henüz yoksa biçim MPV_FORMAT_NONE gelir ve veri boştur.
        guard property.format != MPV_FORMAT_NONE, let data = property.data else { return }
        switch Property(rawValue: String(cString: property.name)) {
        case .time:
            time = data.assumingMemoryBound(to: Double.self).pointee
        case .duration:
            length = data.assumingMemoryBound(to: Double.self).pointee
        case .tracks:
            let tracks = (try? JSONDecoder().decode([Track].self, from: Data((text(data) ?? "").utf8))) ?? []
            audioTracks = tracks.filter { $0.type == "audio" }.map(\.summary)
            subtitles = tracks.filter { $0.type == "sub" }.map(\.summary)
        case .waiting:
            // Yayın takıldı, tampon doluyor.
            let isWaiting = data.assumingMemoryBound(to: CInt.self).pointee != 0
            if isWaiting, phase == .playing { change(to: .opening) }
            if !isWaiting, phase == .opening, time > 0, !isPaused { change(to: .playing) }
        case .shownWidth: videoSize.width = CGFloat(data.assumingMemoryBound(to: Int64.self).pointee)
        case .shownHeight: videoSize.height = CGFloat(data.assumingMemoryBound(to: Int64.self).pointee)
        case .width: facts.width = Int(data.assumingMemoryBound(to: Int64.self).pointee)
        case .height: facts.height = Int(data.assumingMemoryBound(to: Int64.self).pointee)
        case .rate: facts.frameRate = data.assumingMemoryBound(to: Double.self).pointee
        case .video: facts.video = text(data).flatMap { StreamFacts.name(of: $0) }
        case .audio: facts.audio = text(data).flatMap { StreamFacts.name(of: $0) }
        case .transfer:
            range = switch text(data) {
            case "pq": "HDR10"
            case "hlg": "HLG"
            default: nil
            }
        case nil:
            break
        }
    }

    private func text(_ data: UnsafeMutableRawPointer) -> String? {
        data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee.map { String(cString: $0) }
    }

    private func change(to next: EmbeddedPhase) {
        guard next != phase else { return }
        phase = next
        phaseChanged?(next)
    }

    private struct Track: Decodable {
        let id: Int
        let type: String
        let title: String?
        let lang: String?
        let selected: Bool?

        var summary: EmbeddedTrack {
            let name = [title, lang].compactMap { $0 }.joined(separator: " · ")
            return EmbeddedTrack(id: String(id), name: name.isEmpty ? tr("Parça \(id)") : name, isSelected: selected ?? false)
        }
    }
}
