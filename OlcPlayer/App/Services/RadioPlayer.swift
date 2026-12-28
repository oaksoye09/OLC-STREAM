import AVFoundation
import MediaPlayer
import StreamCore

/// Radyo, ekrandan çıkınca ve telefon kilitliyken de çalmayı sürdürür.
@MainActor
@Observable
final class RadioPlayer {
    enum Phase {
        case stopped
        case opening
        case playing
        case failed
    }

    static let favoritesKey = "favoriRadyolar"

    private(set) var station: RadioStation?
    private(set) var phase = Phase.stopped
    /// Radyo gönderiyorsa o an çalan şarkı.
    private(set) var song: RadioSong?
    private(set) var favorites: [RadioStation]
    @ObservationIgnored private let directory: RadioDirectory
    @ObservationIgnored private let player = AVPlayer()
    /// Kilit ekranındaki ileri ve geri düğmelerinin gezdiği liste.
    @ObservationIgnored private var list: [RadioStation] = []
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var playerObservation: NSKeyValueObservation?
    @ObservationIgnored private var songReader: SongReader?
    @ObservationIgnored private var hasCommands = false

    init(directory: RadioDirectory) {
        self.directory = directory
        favorites = Self.savedFavorites
        playerObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.playerChanged() }
        }
    }

    func play(_ station: RadioStation, in list: [RadioStation]) {
        self.list = list
        self.station = station
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        connectCommands()
        open(station)
        Task { await directory.reportListening(to: station) }
    }

    /// Canlı yayın olduğu için duraklatmak bağlantıyı keser, sürdürmek yeniden bağlanır.
    func toggle() {
        guard let station else { return }
        if phase == .stopped || phase == .failed { open(station) } else { pause() }
    }

    /// Başka bir video açılınca çağrılır.
    func stop() {
        guard station != nil else { return }
        pause()
        station = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        setCommandsEnabled(false)
    }

    func isFavorite(_ station: RadioStation) -> Bool {
        favorites.contains { $0.id == station.id }
    }

    func toggleFavorite(_ station: RadioStation) {
        if isFavorite(station) { favorites.removeAll { $0.id == station.id } } else { favorites.append(station) }
        UserDefaults.standard.set(try? JSONEncoder().encode(favorites), forKey: Self.favoritesKey)
    }

    /// Yedek geri yüklendikten sonra kayıtlı listeyi okur.
    func reloadFavorites() {
        favorites = Self.savedFavorites
    }

    private static var savedFavorites: [RadioStation] {
        UserDefaults.standard.data(forKey: favoritesKey)
            .flatMap { try? JSONDecoder().decode([RadioStation].self, from: $0) } ?? []
    }

    private func open(_ station: RadioStation) {
        phase = .opening
        song = nil
        let item = AVPlayerItem(url: station.url)
        let reader = SongReader { [weak self] text in
            guard let self, self.station == station else { return }
            song = RadioSong(streamTitle: text, isTurkish: station.country == "TR")
            updateLockScreen()
        }
        songReader = reader
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(reader, queue: .main)
        item.add(output)
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard let self, self.station == station else { return }
                phase = .failed
                updateLockScreen()
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        updateLockScreen()
        Task { if await LockScreenArtwork.load(station.logo), self.station == station { updateLockScreen() } }
    }

    private func pause() {
        statusObservation = nil
        songReader = nil
        song = nil
        player.replaceCurrentItem(with: nil)
        phase = .stopped
        updateLockScreen()
    }

    private func playerChanged() {
        guard player.currentItem != nil, phase != .failed else { return }
        switch player.timeControlStatus {
        case .playing: phase = .playing
        case .waitingToPlayAtSpecifiedRate: phase = .opening
        // Telefon çaldı veya kulaklık çıkarıldı.
        case .paused: pause()
        @unknown default: break
        }
        updateLockScreen()
    }

    private func move(_ step: Int) {
        guard let station, let index = list.firstIndex(of: station) else { return }
        play(list[(index + step + list.count) % list.count], in: list)
    }

    // MARK: - Kilit ekranı

    private func updateLockScreen() {
        guard let station else { return }
        let detail = song.map { $0.artist.isEmpty ? station.name : "\($0.artist) · \(station.name)" }
        var values: [String: Any] = [
            MPMediaItemPropertyTitle: song?.title ?? station.name,
            MPMediaItemPropertyArtist: detail ?? "\(appName) Radyo",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
        ]
        values[MPMediaItemPropertyArtwork] = LockScreenArtwork.ready(for: station.logo)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = values
    }

    private func connectCommands() {
        setCommandsEnabled(true)
        guard !hasCommands else { return }
        hasCommands = true
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { if $0.phase != .playing { $0.toggle() } }
        add(center.pauseCommand) { $0.pause() }
        add(center.togglePlayPauseCommand) { $0.toggle() }
        add(center.nextTrackCommand) { $0.move(1) }
        add(center.previousTrackCommand) { $0.move(-1) }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor @Sendable (RadioPlayer) -> Void) {
        command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                if let self, station != nil { action(self) }
            }
            return .success
        }
    }

    /// Video izlerken kilit ekranı düğmeleri radyoya gitmez.
    private func setCommandsEnabled(_ isEnabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = isEnabled
        center.previousTrackCommand.isEnabled = isEnabled
    }
}

/// Yayının içinden gelen şarkı adını okur.
private final class SongReader: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let received: @MainActor @Sendable (String) -> Void

    init(received: @escaping @MainActor @Sendable (String) -> Void) {
        self.received = received
    }

    func metadataOutput(
        _ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        let items = groups.flatMap(\.items)
        func text(_ identifier: AVMetadataIdentifier) -> String? {
            items.last { $0.identifier == identifier }?.stringValue
        }
        let song: String
        if let title = text(.icyMetadataStreamTitle) {
            song = title
        } else if let title = text(.id3MetadataTitleDescription) {
            song = [text(.id3MetadataLeadPerformer), title].compactMap(\.self).joined(separator: " - ")
        } else {
            return
        }
        Task { @MainActor [received] in received(song) }
    }
}
