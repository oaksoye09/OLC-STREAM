import AVFoundation
import StreamCore
import SwiftUI

/// Sekmelerin en üstünde kendiliğinden ilerleyen büyük kartlar. Elle kaydırınca süre baştan başlar.
struct MixCarousel<Item: Identifiable, Accessory: View, Card: View>: View where Item.ID == String {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabVisible) private var isTabVisible
    @State private var centered: String?
    /// Yayın açılırken ön izleme bağlantıyı bırakır, tek bağlantılı hesaplar yoksa kanalı açamaz.
    @State private var isOpening = false
    let title: String
    let items: [Item]
    let pause: Duration
    /// Son karttan sonra çağrılır. Yeni kartlar gelmezse başa dönülür.
    var finished: () -> Void = {}
    @ViewBuilder let accessory: Accessory
    /// İkinci değer kartın ortada ve ekranda olduğunu söyler, ön izleme yalnızca onda oynar.
    @ViewBuilder let card: (Item, Bool) -> Card

    private struct Turn: Equatable {
        let centered: String?
        let isActive: Bool
        let ids: [String]
    }

    private var isActive: Bool { isTabVisible && !isOpening && scenePhase == .active }

    var body: some View {
        let ids = items.map(\.id)
        // Kartlar yenilenince ortadaki listeden çıkmış olabilir, o zaman baştaki geçerlidir.
        let current = centered.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.title2.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                accessory.font(.subheadline.weight(.medium)).glassButton().controlSize(.small)
            }
            .padding(.horizontal)
            BigCards {
                ForEach(items) { item in
                    card(item, isActive && item.id == current).modifier(BigCardFrame())
                }
            }
            .scrollPosition(id: $centered)
        }
        .onAppear { isOpening = false }
        .onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { _ in isOpening = true }
        .onChange(of: ids) { centered = ids.first }
        // Kapalı kanalın önünde beklenmez.
        .onReceive(NotificationCenter.default.publisher(for: .channelPreviewFailed)) { failed in
            if isActive, ids.count > 1, failed.object as? String == current { advance(from: current, in: ids) }
        }
        .task(id: Turn(centered: current, isActive: isActive, ids: ids)) {
            guard isActive, ids.count > 1 else { return }
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            advance(from: current, in: ids)
        }
    }

    private func advance(from current: String?, in ids: [String]) {
        let index = ids.firstIndex { $0 == current } ?? 0
        if index + 1 == ids.count { finished() }
        withAnimation { centered = ids[(index + 1) % ids.count] }
    }
}

/// Sekmelerin başındaki kartların sesi. Açık gelir, kartın yanındaki hoparlörle kapanır.
enum PreviewSound {
    static let key = "onIzlemeSesi"

    /// Telefon sessiz moddayken de ses gelsin.
    static func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}

struct PreviewSoundButton: View {
    @AppStorage(PreviewSound.key) private var hasSound = true

    var body: some View {
        Button(hasSound ? "Sesi kapat" : "Sesi aç", systemImage: hasSound ? "speaker.wave.2.fill" : "speaker.slash.fill") {
            hasSound.toggle()
        }
        .labelStyle(.iconOnly)
        .glassButton(isLit: hasSound)
        .sensoryFeedback(.impact, trigger: hasSound)
    }
}

/// Basınca titrer, simgesi zıplar ve menü rengiyle dolu kalır. Her basışta yeni kartlar gelir.
private struct ShuffleButton: View {
    let title: String
    var isLoading = false
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Label(title, systemImage: "shuffle")
                .labelStyle(.iconOnly)
                .symbolEffect(.bounce, value: taps)
                .opacity(isLoading ? 0 : 1)
                .overlay { if isLoading { ProgressView().controlSize(.small).tint(.white) } }
        }
        .glassButton(isLit: taps > 0 || isLoading)
        .allowsHitTesting(!isLoading)
        .sensoryFeedback(.impact, trigger: taps)
    }
}

/// Canlı'nın en üstü: bütün hesaplardan karışık kanallar. Sıra bitince yenileri gelir.
struct ChannelMix: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(OnAirFilms.previewKey) private var showsPreview = true
    @State private var channels: [MediaItem] = []
    @State private var round = Int(Date.now.timeIntervalSince1970 / 60)

    var body: some View {
        Group {
            if channels.isEmpty {
                // `task` bağlanacak bir görünüm ister.
                Color.clear.frame(height: 0)
            } else {
                MixCarousel(title: "Kanallarda ne var?", items: channels, pause: .seconds(25)) {
                    round += 1
                } accessory: {
                    HStack(spacing: 8) {
                        if showsPreview { PreviewSoundButton() }
                        ShuffleButton(title: "Başka kanallar") { round += 1 }
                    }
                } card: { channel, isCentered in
                    NavigationLink(value: channel) {
                        ChannelBigCard(
                            channel: channel, live: isCentered && showsPreview && !radio.isOn ? channel : nil,
                            showsProgramme: true)
                    }
                }
            }
        }
        .task(id: "\(round)-\(model.isLoading(.live))") {
            // Hesaplar gelirken gösterilen kanallar yerinde kalır.
            guard channels.isEmpty || !model.isLoading(.live), let catalog = model.catalog(of: .live) else { return }
            let round = round
            let next = await Task.detached { catalog.channelMix(round: round, count: 12) }.value
            if !Task.isCancelled, !next.isEmpty { channels = next }
        }
    }
}

/// Ana sayfa, Film ve Dizi'nin en üstü. Ortadakinin içinden bir bölüm oynar, süre dolunca sıradakine geçer.
struct TitleMix<Accessory: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(TitlePreview.enabledKey) private var showsPreview = true
    let title: String
    let items: [MediaItem]
    /// Karıştır'a basınca ilk altmıştan rastgele seçilenler.
    @State private var shuffled: [MediaItem]?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        let shown = Array((shuffled ?? items).lazy.filter { model.artworkURL(of: $0) != nil }.prefix(12))
        if !shown.isEmpty {
            MixCarousel(
                title: title, items: shown, pause: .seconds(25), finished: {}
            ) {
                HStack(spacing: 8) {
                    if showsPreview { PreviewSoundButton() }
                    ShuffleButton(title: "Karıştır") { shuffled = items.prefix(60).shuffled() }
                    accessory
                }
            } card: { item, isCentered in
                NavigationLink(value: item) {
                    TitleMixCard(item: item, isPlaying: isCentered && showsPreview && !radio.isOn)
                }
            }
            .onChange(of: items.first?.id) { shuffled = nil }
        }
    }
}

private struct TitleMixCard: View {
    @AppStorage(PreviewSound.key) private var hasSound = true
    let item: MediaItem
    let isPlaying: Bool

    var body: some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { Artwork(item: item).blur(radius: 24).opacity(0.6) }
            .overlay { Artwork(item: item).aspectRatio(2 / 3, contentMode: .fit).padding(.vertical, 10) }
            .overlay { if isPlaying { TitlePreview(item: item, hasSound: hasSound).id("\(item.id)-\(hasSound)").allowsHitTesting(false).accessibilityHidden(true) } }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    SourceLabel(item: item)
                }
                .foregroundStyle(.white)
                .padding()
            }
            .clipped()
            .cardShape(26)
    }
}

/// Filmin veya dizinin ilk bölümünün içinden görüntü. Açılamazsa afiş görünmeye devam eder.
struct TitlePreview: View {
    static let enabledKey = "filmOnIzleme"

    @Environment(AppModel.self) private var model
    let item: MediaItem
    var hasSound = false
    /// Kendiliğinden başlayan ön izleme, başka uygulamada çalan müziği durdurmaz.
    var yieldsToMusic = true
    var onReady: () -> Void = {}
    var onFailure: () -> Void = {}
    @State private var player = AVPlayer()
    @State private var embedded: VLCPlayback?
    /// iPhone'un oynatıcısının açamadığı sunucular, dosya türüne göre. Sonraki filmler beklemeden VLC ile başlar.
    @MainActor private static var embeddedHosts: Set<String> = []

    var body: some View {
        ZStack {
            PreviewLayer(player: player)
            if let embedded { EmbeddedSurface(playback: embedded).opacity(embedded.time > 0 ? 1 : 0) }
        }
        .task {
            // Kaydırırken geçilen her filme bağlanılmaz.
            if yieldsToMusic {
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil,
                    !AVAudioSession.sharedInstance().isOtherAudioPlaying
                else { return }
            }
            if hasSound { PreviewSound.activate() }
            if let url = await address(), !Task.isCancelled, await play(url) { return onReady() }
            guard !Task.isCancelled else { return }
            close()
            onFailure()
        }
        .onDisappear(perform: close)
    }

    private func close() {
        player.replaceCurrentItem(with: nil)
        embedded?.stop()
        embedded = nil
    }

    private func address() async -> URL? {
        if item.kind == .movie { return try? await model.streams(for: .movie(item)).first?.url }
        guard let episode = try? await model.seriesDetails(item).seasons.first?.episodes.first else { return nil }
        return try? await model.streams(for: .episode(episode, series: item)).first?.url
    }

    /// Jenerik yerine filmin içinden bir yer gösterilir. Görüntü gelince `true` döner.
    private func play(_ url: URL) async -> Bool {
        let host = "\(url.host ?? "") \(url.pathExtension)"
        let triesSystem = !PlaybackSupport.needsEmbeddedPlayer(url) && !Self.embeddedHosts.contains(host)
        if triesSystem {
            let stream = StreamIdentity.item(url: url)
            stream.preferredPeakBitRate = hasSound ? 4_000_000 : 1_500_000
            player.isMuted = !hasSound
            player.replaceCurrentItem(with: stream)
            player.play()
            if await waits(5, for: { stream.presentationSize != .zero }, orUntil: { stream.status == .failed }) {
                let length = stream.duration.seconds
                if length.isFinite, length > 0 {
                    await player.seek(to: CMTime(seconds: length * 0.15, preferredTimescale: 600))
                }
                return !Task.isCancelled
            }
            // iPhone'un oynatıcısı açamadı, bağlantı bırakılınca VLC denenir.
            player.replaceCurrentItem(with: nil)
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return false }
        }
        let playback = VLCPlayback(url: url, opensFast: true, buffer: 0, isSilent: !hasSound, caching: 700)
        embedded = playback
        playback.play()
        let hasFailed = { playback.phase == .failed || playback.phase == .ended }
        guard await waits(12, for: { playback.time > 0 && playback.length > 0 }, orUntil: hasFailed) else {
            return playback.time > 0
        }
        if triesSystem { Self.embeddedHosts.insert(host) }
        playback.seek(to: playback.length * 0.15)
        return true
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

/// Radyolarda o an çalan şarkılar.
@MainActor
@Observable
final class SongMix {
    struct Card: Identifiable {
        var id: String { station.id }
        let station: RadioStation
        /// Radyo göndermiyorsa yoktur.
        let song: RadioSong?
        let picture: URL?
    }

    static let enabledKey = "radyoSarkilari"
    private static let size = 12

    private(set) var cards: [Card] = []
    /// Değişince sıradaki radyolara sorulur.
    private(set) var round = 0
    /// Karıştırılan kartlar henüz gelmedi.
    private(set) var isShuffling = false
    @ObservationIgnored private(set) var stations: [RadioStation] = []
    /// Yalnızca favoriler, şarkı adı göndermeyenler de içinde.
    private let onlyFavorites: Bool

    init(onlyFavorites: Bool = false) { self.onlyFavorites = onlyFavorites }

    func next() { round += 1 }

    func shuffle() {
        stations.shuffle()
        isShuffling = true
        round += 1
    }

    /// Favoriler ve her ülkeden çok dinlenenler, karışık.
    func loadStations(favorites: [RadioStation]) async {
        if onlyFavorites {
            // Karıştırılmış sıra, favoriler değişmedikçe korunur.
            if Set(stations) != Set(favorites) { stations = favorites }
            return
        }
        guard stations.isEmpty else { return }
        let popular = (try? await RadioDirectory(http: URLSessionFetcher()).worldwide(perCountry: 12)) ?? []
        guard !Task.isCancelled, stations.isEmpty else { return }
        let liked = Set(favorites.map(\.id))
        stations = (favorites + popular.filter { !liked.contains($0.id) }).shuffled()
    }

    func load(favorites: [RadioStation]) async {
        defer { if !Task.isCancelled { isShuffling = false } }
        await loadStations(favorites: favorites)
        guard !stations.isEmpty else {
            cards = []
            return
        }
        // Şarkı adı göndermeyen radyolar çok, yeterince kart çıkana kadar birkaç grup denenir.
        var found: [Card] = []
        let groups = (stations.count + Self.size - 1) / Self.size
        for step in 0..<min(3, groups) {
            let start = (round * 3 + step) % groups * Self.size
            let asked = Array(stations[start..<min(start + Self.size, stations.count)])
            found += await Self.cards(of: asked, includesSilent: onlyFavorites)
            guard !Task.isCancelled else { return }
            if cards.isEmpty, !found.isEmpty { cards = found }
        }
        if !found.isEmpty { cards = found }
    }

    private nonisolated static func cards(of stations: [RadioStation], includesSilent: Bool) async -> [Card] {
        await withTaskGroup(of: (Int, Card?).self) { group in
            for (index, station) in stations.enumerated() {
                group.addTask {
                    guard let text = await IcyTitle.current(at: station.url),
                        let song = RadioSong(streamTitle: text, isTurkish: station.country == "TR"), !song.artist.isEmpty
                    else { return (index, includesSilent ? Card(station: station, song: nil, picture: nil) : nil) }
                    let picture = await ArtistArtwork(http: URLSessionFetcher()).artwork(for: song.artist, title: song.title)
                    return (index, Card(station: station, song: song, picture: picture))
                }
            }
            var found: [(Int, Card)] = []
            for await (index, card) in group { if let card { found.append((index, card)) } }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

struct SongCarousel: View {
    private struct Turn: Equatable {
        let isPlaying: Bool
        let requests: Int
    }

    @Environment(RadioPlayer.self) private var radio
    @AppStorage(PreviewSound.key) private var hasSound = true
    let mix: SongMix

    var body: some View {
        MixCarousel(title: "Şu an çalan şarkılar", items: mix.cards, pause: .seconds(sounds ? 12 : 8), finished: mix.next) {
            HStack(spacing: 8) {
                Button(sounds ? "Sesi kapat" : "Sesi aç", systemImage: sounds ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                    if sounds {
                        hasSound = false
                        radio.leaveTour()
                    } else {
                        hasSound = true
                        radio.resumeTour()
                    }
                }
                .glassButton(isLit: sounds)
                .sensoryFeedback(.impact, trigger: sounds)
                ShuffleButton(title: "Karıştır", isLoading: mix.isShuffling) { mix.shuffle() }
            }
            .labelStyle(.iconOnly)
        } card: { card, isCentered in
            Button { radio.play(card.station, in: mix.cards.map(\.station)) } label: { label(card) }
                .accessibilityHint("Radyoyu açar")
                .onChange(of: Turn(isPlaying: isCentered && sounds, requests: radio.tourRequests), initial: true) { _, turn in
                    // Başka uygulamada müzik çalarken ses ancak kullanıcı isterse açılır.
                    guard turn.isPlaying, turn.requests > 0 || radio.isOn || !AVAudioSession.sharedInstance().isOtherAudioPlaying
                    else { return }
                    radio.tour(card.station, in: mix.cards.map(\.station))
                }
                .onChange(of: radio.phase) { _, phase in
                    // Açılmayan radyonun önünde beklenmez.
                    guard phase == .failed, isCentered, radio.isTouring else { return }
                    NotificationCenter.default.post(name: .channelPreviewFailed, object: card.id)
                }
        }
        .padding(.vertical, 8)
    }

    /// Kullanıcı bir radyo seçince kartlar sessizce dönmeyi sürdürür.
    private var sounds: Bool { hasSound && !radio.isHeld }

    private func place(of station: RadioStation) -> String {
        let country = Locale(identifier: "tr").localizedString(forRegionCode: station.country)
        return [station.name, country].compactMap { $0 }.joined(separator: " · ")
    }

    private func label(_ card: SongMix.Card) -> some View {
        HStack(spacing: 14) {
            AsyncImage(url: card.picture ?? card.station.logo) { $0.resizable().scaledToFill() } placeholder: {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
            }
            .frame(width: 110, height: 110)
            .background(.fill.tertiary)
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let song = card.song {
                    Text(song.title).font(.headline).lineLimit(2)
                    Text(song.artist).font(.subheadline).lineLimit(1)
                }
                Text(place(of: card.station)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: radio.station?.id == card.station.id ? "waveform" : "play.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cardShape(26)
    }
}
