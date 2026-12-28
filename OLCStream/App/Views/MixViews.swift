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
                    Button("Başka kanallar", systemImage: "shuffle") { round += 1 }.labelStyle(.iconOnly)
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

/// Film ve Dizi'nin en üstü: en son eklenenler. Ortadakinden sessiz bir bölüm oynar.
struct TitleMix<Accessory: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(TitlePreview.enabledKey) private var showsPreview = true
    let kind: MediaKind
    let items: [MediaItem]
    @ViewBuilder let accessory: Accessory

    var body: some View {
        let shown = Array(items.lazy.filter { model.artworkURL(of: $0) != nil }.prefix(12))
        if !shown.isEmpty {
            MixCarousel(
                title: kind == .movie ? "Yeni eklenen filmler" : "Yeni eklenen diziler", items: shown, pause: .seconds(25), finished: {}
            ) {
                accessory
            } card: { item, isCentered in
                NavigationLink(value: item) {
                    TitleMixCard(item: item, isPlaying: isCentered && showsPreview && !radio.isOn)
                }
            }
        }
    }
}

private struct TitleMixCard: View {
    let item: MediaItem
    let isPlaying: Bool

    var body: some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { Artwork(item: item).blur(radius: 24).opacity(0.6) }
            .overlay { Artwork(item: item).aspectRatio(2 / 3, contentMode: .fit).padding(.vertical, 10) }
            .overlay { if isPlaying { TitlePreview(item: item).id(item.id).allowsHitTesting(false).accessibilityHidden(true) } }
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

/// Filmin veya dizinin ilk bölümünün içinden sessiz görüntü. Açılamazsa afiş görünmeye devam eder.
struct TitlePreview: View {
    static let enabledKey = "filmOnIzleme"

    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// Tarama ekranı sesi açar.
    var hasSound = false
    var onReady: () -> Void = {}
    var onFailure: () -> Void = {}
    @State private var player = AVPlayer()
    @State private var embedded: VLCPlayback?

    var body: some View {
        ZStack {
            PreviewLayer(player: player)
            if let embedded { EmbeddedSurface(playback: embedded).opacity(embedded.time > 0 ? 1 : 0) }
        }
        .task {
            // Kaydırırken geçilen her filme bağlanılmaz. Sessiz de olsa oynatmak başka uygulamadaki müziği durdurabilir.
            if !hasSound {
                guard (try? await Task.sleep(for: .seconds(1.5))) != nil,
                    !AVAudioSession.sharedInstance().isOtherAudioPlaying
                else { return }
            }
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
        if !PlaybackSupport.needsEmbeddedPlayer(url) {
            let stream = StreamIdentity.item(url: url)
            stream.preferredPeakBitRate = hasSound ? 4_000_000 : 1_500_000
            player.isMuted = !hasSound
            player.replaceCurrentItem(with: stream)
            player.play()
            if await waits(8, for: { stream.presentationSize != .zero }, orUntil: { stream.status == .failed }) {
                let length = stream.duration.seconds
                if length.isFinite, length > 0 {
                    await player.seek(to: CMTime(seconds: length * 0.15, preferredTimescale: 600))
                }
                return !Task.isCancelled
            }
            // iPhone'un oynatıcısı açamadı, bağlantı bırakılınca VLC denenir.
            player.replaceCurrentItem(with: nil)
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return false }
        }
        let playback = VLCPlayback(url: url, opensFast: true, buffer: 0, isSilent: !hasSound)
        embedded = playback
        playback.play()
        let hasFailed = { playback.phase == .failed || playback.phase == .ended }
        guard await waits(12, for: { playback.time > 0 && playback.length > 0 }, orUntil: hasFailed) else {
            return playback.time > 0
        }
        playback.seek(to: playback.length * 0.15)
        return true
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 5) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(200))) != nil else { return false }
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
        let song: RadioSong
        let picture: URL?
    }

    static let enabledKey = "radyoSarkilari"
    private static let size = 12

    private(set) var cards: [Card] = []
    /// Değişince sıradaki radyolara sorulur.
    private(set) var round = 0
    @ObservationIgnored private(set) var stations: [RadioStation] = []

    func next() { round += 1 }

    func shuffle() {
        stations.shuffle()
        round += 1
    }

    /// Favoriler ve Türkiye'de en çok dinlenenler.
    func loadStations(favorites: [RadioStation]) async {
        guard stations.isEmpty else { return }
        let popular = (try? await RadioDirectory(http: URLSessionFetcher()).stations(in: "TR")) ?? []
        guard !Task.isCancelled, stations.isEmpty else { return }
        let liked = Set(favorites.map(\.id))
        stations = favorites + popular.prefix(80).filter { !liked.contains($0.id) }
    }

    func load(favorites: [RadioStation]) async {
        await loadStations(favorites: favorites)
        guard !stations.isEmpty else { return }
        // Şarkı adı göndermeyen radyolar çok, yeterince kart çıkana kadar birkaç grup denenir.
        var found: [Card] = []
        let groups = (stations.count + Self.size - 1) / Self.size
        for step in 0..<min(3, groups) {
            let start = (round * 3 + step) % groups * Self.size
            let asked = Array(stations[start..<min(start + Self.size, stations.count)])
            found += await Self.cards(of: asked)
            guard !Task.isCancelled else { return }
            if cards.isEmpty, !found.isEmpty { cards = found }
        }
        if !found.isEmpty { cards = found }
    }

    private nonisolated static func cards(of stations: [RadioStation]) async -> [Card] {
        await withTaskGroup(of: (Int, Card?).self) { group in
            for (index, station) in stations.enumerated() {
                group.addTask {
                    guard let text = await IcyTitle.current(at: station.url),
                        let song = RadioSong(streamTitle: text, isTurkish: station.country == "TR"), !song.artist.isEmpty
                    else { return (index, nil) }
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
    @Environment(RadioPlayer.self) private var radio
    let mix: SongMix

    var body: some View {
        MixCarousel(title: "Şu an çalan şarkılar", items: mix.cards, pause: .seconds(8), finished: mix.next) {
            Button("Karıştır", systemImage: "shuffle") { mix.shuffle() }.labelStyle(.iconOnly)
        } card: { card, _ in
            Button { radio.play(card.station, in: mix.cards.map(\.station)) } label: { label(card) }
                .accessibilityHint("Radyoyu açar")
        }
        .padding(.vertical, 8)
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
                Text(card.song.title).font(.headline).lineLimit(2)
                Text(card.song.artist).font(.subheadline).lineLimit(1)
                Text(card.station.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
