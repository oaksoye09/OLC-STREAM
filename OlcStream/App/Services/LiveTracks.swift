import StreamCore
import AVFoundation

/// Canlı TV'nin altyazı ayarı ve oynatıcıdan en son elle seçilen ses ile altyazı.
enum LiveTracks {
    /// Boş değer "son seçtiğim", `off` kapalı, ötekiler dil kodudur.
    static let subtitleKey = "canliAltyazi"
    static let lastAudioKey = "canliSonSes"
    static let lastSubtitleKey = "canliSonAltyazi"
    static let off = "kapali"

    static func rememberAudio(_ name: String) {
        UserDefaults.standard.set(AudioLanguage.guess(from: name)?.rawValue, forKey: lastAudioKey)
    }

    /// `nil` altyazının kapatıldığını söyler.
    static func rememberSubtitle(_ name: String?) {
        UserDefaults.standard.set(name.map { AudioLanguage.guess(from: $0)?.rawValue ?? "" } ?? off, forKey: lastSubtitleKey)
    }

    enum Choice {
        case leave
        case off
        case track(String)
    }

    /// Yeni açılan yayında altyazıya ne yapılacağı. İstenen dil yoksa yayın olduğu gibi bırakılır.
    static func subtitle(among tracks: [EmbeddedTrack]) -> Choice {
        let chosen = UserDefaults.standard.string(forKey: subtitleKey) ?? ""
        let wanted = chosen.isEmpty ? UserDefaults.standard.string(forKey: lastSubtitleKey) ?? "" : chosen
        let selected = tracks.first(where: \.isSelected)
        if wanted == off { return selected == nil ? .leave : .off }
        guard let language = AudioLanguage(rawValue: wanted), let match = tracks.first(where: { language.matches($0.name) }),
            match.id != selected?.id
        else { return .leave }
        return .track(match.id)
    }
}

/// iPhone'un oynatıcısındaki yayının ses ve altyazı seçenekleri. Sıra numarası seçeneğin kimliğidir.
@MainActor
struct SystemTracks {
    let item: AVPlayerItem
    private let audioGroup: AVMediaSelectionGroup?
    private let subtitleGroup: AVMediaSelectionGroup?
    private(set) var audio: [EmbeddedTrack] = []
    private(set) var subtitles: [EmbeddedTrack] = []

    init(of item: AVPlayerItem) async {
        self.item = item
        audioGroup = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        subtitleGroup = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        read()
    }

    private mutating func read() {
        audio = Self.tracks(in: audioGroup, of: item)
        subtitles = Self.tracks(in: subtitleGroup, of: item)
    }

    mutating func selectAudio(_ id: String) {
        guard let audioGroup, let index = Int(id), audioGroup.options.indices.contains(index) else { return }
        item.select(audioGroup.options[index], in: audioGroup)
        read()
    }

    mutating func selectSubtitle(_ id: String?) {
        guard let subtitleGroup else { return }
        if let index = id.flatMap({ Int($0) }), subtitleGroup.options.indices.contains(index) {
            item.select(subtitleGroup.options[index], in: subtitleGroup)
        } else {
            item.select(nil, in: subtitleGroup)
        }
        read()
    }

    private static func tracks(in group: AVMediaSelectionGroup?, of item: AVPlayerItem) -> [EmbeddedTrack] {
        guard let group else { return [] }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        let turkish = AppLanguage.locale
        return group.options.enumerated().map { index, option in
            EmbeddedTrack(id: String(index), name: option.displayName(with: turkish), isSelected: option == selected)
        }
    }
}
