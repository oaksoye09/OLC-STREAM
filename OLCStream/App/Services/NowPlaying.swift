import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

/// Kilit ekranında, Denetim Merkezi'nde ve Dynamic Island'da oynayan yayını gösterir.
/// Radyonun bilgisini `RadioPlayer` kendi yazar.
@MainActor
final class NowPlaying {
    struct Info: Equatable {
        var title: String
        var detail: String
        var isPlaying: Bool
        /// Canlı yayında `nil`.
        var position: Double?
        var length: Double?
        /// Kanalın logosu.
        var picture: URL?
    }

    struct Controls {
        var toggle: () -> Void
        /// Canlı yayında sonraki (1) veya önceki (-1) kanala geçer.
        var move: ((Int) -> Void)?
        var seek: ((Double) -> Void)?
    }

    static let shared = NowPlaying()

    private var info: Info?
    private var controls: Controls?
    private var owner: UUID?
    private var hasCommands = false

    func show(_ info: Info, controls: Controls, owner: UUID) {
        self.info = info
        self.controls = controls
        self.owner = owner
        connectCommands()
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = controls.move != nil
        center.previousTrackCommand.isEnabled = controls.move != nil
        center.changePlaybackPositionCommand.isEnabled = controls.seek != nil
        var values: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyArtist: info.detail,
            MPNowPlayingInfoPropertyIsLiveStream: info.length == nil,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? 1.0 : 0.0,
        ]
        if let position = info.position, let length = info.length {
            values[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
            values[MPMediaItemPropertyPlaybackDuration] = length
        }
        values[MPMediaItemPropertyArtwork] = LockScreenArtwork.ready(for: info.picture)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = values
        Task {
            // Resim inene kadar başka bir yayına geçilmiş olabilir.
            guard await LockScreenArtwork.load(info.picture), self.owner == owner, self.info?.picture == info.picture
            else { return }
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] =
                LockScreenArtwork.ready(for: info.picture)
        }
    }

    /// Başka bir ekran bu arada kendi yayınını gösterdiyse ona dokunmaz.
    func clear(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        info = nil
        controls = nil
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func connectCommands() {
        guard !hasCommands else { return }
        hasCommands = true
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { if $0.info?.isPlaying == false { $0.controls?.toggle() } }
        add(center.pauseCommand) { if $0.info?.isPlaying == true { $0.controls?.toggle() } }
        add(center.togglePlayPauseCommand) { $0.controls?.toggle() }
        add(center.nextTrackCommand) { $0.controls?.move?(1) }
        add(center.previousTrackCommand) { $0.controls?.move?(-1) }
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor [weak self] in self?.controls?.seek?(time) }
            return .success
        }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor @Sendable (NowPlaying) -> Void) {
        command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in if let self { action(self) } }
            return .success
        }
    }
}

extension View {
    /// `info` boşken hiçbir şey göstermez.
    func showsNowPlaying(_ info: NowPlaying.Info?, controls: NowPlaying.Controls) -> some View {
        modifier(NowPlayingModifier(info: info, controls: controls))
    }
}

private struct NowPlayingModifier: ViewModifier {
    let info: NowPlaying.Info?
    let controls: NowPlaying.Controls
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: info, initial: true) {
                if let info {
                    NowPlaying.shared.show(info, controls: controls, owner: owner)
                } else {
                    NowPlaying.shared.clear(owner: owner)
                }
            }
            .onDisappear { NowPlaying.shared.clear(owner: owner) }
    }
}

extension AVPlayerItem {
    /// iPhone'un oynatıcısı kilit ekranı bilgisini buradan alır.
    func setTitle(_ title: String) {
        let entry = AVMutableMetadataItem()
        entry.identifier = .commonIdentifierTitle
        entry.value = title as NSString
        entry.extendedLanguageTag = "und"
        externalMetadata = [entry]
    }
}
