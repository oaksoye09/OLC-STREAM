import AVFoundation
import StreamCore
import SwiftUI

/// Ücretsiz film, canlı yayın veya kamera kartı.
struct FreeCard: Identifiable, Hashable {
    enum Source: Hashable {
        case youTube(WebVideo, startsAt: Int)
        case stream(URL)
    }

    let id: String
    let title: String
    var facts = ""
    var picture: URL?
    let source: Source
    /// Yol kameralarının sesi yoktur.
    var isSilent = false
    /// Yol veya şehir kamerasıysa kendisi.
    private(set) var camera: TrafficCamera?
    /// YouTube'daki kameraların bazısı sesli yayın yapar, sesleri ayrı düğmeyle açılır.
    var isCamera = false

    /// Film, jeneriğinden sonra bir yerden gösterilir.
    init(_ film: FreeFilm) {
        id = film.id
        title = film.title
        facts = "\(film.minutes) dk · \(film.owner)"
        picture = film.backdrop
        source = .youTube(film.video, startsAt: film.minutes * 60 * 15 / 100)
    }

    init(_ video: WebVideo, facts: String = "", isCamera: Bool = false) {
        id = video.id
        title = video.name
        self.facts = facts
        picture = video.picture
        source = .youTube(video, startsAt: 0)
        self.isCamera = isCamera
    }

    init(_ channel: OpenChannel, facts: String) {
        id = channel.stream.absoluteString
        title = channel.name
        self.facts = facts
        source = .stream(channel.stream)
    }

    /// Yalnızca fotoğraf veren kameranın kartı olmaz.
    init?(_ camera: TrafficCamera) {
        guard let stream = camera.stream else { return nil }
        id = camera.id
        title = camera.name
        facts = camera.place
        picture = camera.picture
        source = .stream(stream)
        isSilent = true
        self.camera = camera
    }

    /// Sesi çalınabilen kanal.
    var station: RadioStation? {
        guard case .stream(let url) = source, !isSilent else { return nil }
        return RadioStation(id: id, name: title, url: url, logo: picture, country: "", tags: nil)
    }

    /// Küçük pencerede açılabilen yayın. YouTube buna izin vermez.
    @MainActor var track: LockTrack? {
        guard case .stream(let url) = source else { return nil }
        return LockTrack(RadioStation(id: id, name: title, url: url, logo: picture, country: "", tags: nil), isSilent: isSilent)
    }

    var video: WebVideo? {
        if case .youTube(let video, _) = source { video } else { nil }
    }
}

/// Hesap istemeyen yayınların kendiliğinden ilerleyen kartları: Keşfet, Kamera ve onların sayfaları.
struct FreeMix: View {
    private static let size = 12

    @Environment(\.isTabVisible) private var isTabVisible
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(CardOrder.key) private var isShuffled = false
    @AppStorage(TitlePreview.enabledKey) private var previewsFilms = true
    @AppStorage(OnAirFilms.previewKey) private var previewsLive = true
    let title: String
    let cards: [FreeCard]
    var isLive = false
    /// Daha önce gösterilenler sonda. Karışık açıkken rastgele sırayla.
    @State private var ordered: [FreeCard]?
    @State private var page = 0
    /// Üstüne başka sayfa açılınca oynatıcı kapanır.
    @State private var isShown = true
    @State private var browser: WebPage?
    @AppStorage(PreviewSound.key) private var hasSound = PreviewSound.isOnAtFirst

    private var isCamera: Bool { cards.first?.isCamera ?? false }
    private var plays: Bool { (isLive ? previewsLive : previewsFilms) && !radio.isOn }

    var body: some View {
        let all = ordered ?? cards
        let pages = max(1, (all.count + Self.size - 1) / Self.size)
        let shown = Array(all.dropFirst(page % pages * Self.size).prefix(Self.size))
        if !shown.isEmpty {
            let list = WebVideoList(title: title, videos: shown.compactMap(\.video))
            MixCarousel(
                section: isCamera ? .camera : .discover, title: title, items: shown, pause: .seconds(25), waitsForPlayback: plays, finished: { page += 1 },
                stopInsets: EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 16 + StopButton.size + 8),
                lockTour: lockTour(all), floatingTour: floatingTour(all), startsFresh: true,
                endless: Set(shown.filter { isLive || $0.isEndless }.map(\.id))
            ) {
                HStack(spacing: 8) {
                    if plays, shown.contains(where: { !$0.isSilent }) { PreviewSoundButton(isCamera: isCamera) }
                    ShuffleButton()
                }
            } card: { card, isCentered in
                FreeMixCard(card: card, list: list, isPlaying: isCentered && plays) { browser = WebPage(url: $0) }
            }
            .environment(\.isTabVisible, isTabVisible && isShown && browser == nil)
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            .onChange(of: isShuffled) {
                ordered = nil
                page = 0
            }
            .task(id: CardsVersion(isShuffled: isShuffled, ids: cards.map { $0.id + $0.facts })) {
                ordered = SeenCards.arranged(cards, after: ordered, isShuffled: isShuffled, in: isCamera ? .camera : .discover)
            }
            .fullScreenCover(item: $browser) { SafariView(url: $0.url).ignoresSafeArea() }
        }
    }
}

private extension FreeCard {
    /// Canlı yayınların sonu yoktur.
    var isEndless: Bool {
        switch source {
        case .youTube(let video, _): video.channel != nil
        case .stream: true
        }
    }
}

extension FreeMix {
    /// Yalnızca yayıncının kendi adresinden açılan kanallar. YouTube, ekran kapalıyken çalmaya izin vermez.
    private func lockTour(_ cards: [FreeCard]) -> LockTour? {
        guard cards.contains(where: { $0.station != nil }) else { return nil }
        return LockTour(section: .discover, cards: isCamera ? .camera : .discover, isAudible: plays && hasSound) { cards.compactMap(\.station).map { LockTrack($0) } }
    }
}

extension FreeMix {
    private func floatingTour(_ cards: [FreeCard]) -> LockTour? {
        guard cards.contains(where: { $0.track != nil }) else { return nil }
        return LockTour(section: .discover, cards: isCamera ? .camera : .discover, isAudible: hasSound) { cards.compactMap { $0.track } }
    }
}

/// YouTube, oynatıcısının üstüne yazı veya düğme konmasına izin vermez. Bu yüzden ad ve düğmeler görüntünün altındadır.
private struct FreeMixCard: View {
    @AppStorage(PreviewSound.key) private var previewSound = PreviewSound.isOnAtFirst
    @AppStorage(PreviewSound.cameraKey) private var cameraSound = PreviewSound.isOnAtFirst
    let card: FreeCard
    let list: WebVideoList
    let isPlaying: Bool
    let openPage: (URL) -> Void

    private var hasSound: Bool { card.isCamera ? cameraSound : previewSound }

    var body: some View {
        VStack(spacing: 0) {
            link {
                WebPicture(url: card.picture)
                    .overlay {
                        if card.picture == nil { Image(systemName: "tv").font(.largeTitle).foregroundStyle(.secondary) }
                    }
            }
            .overlay {
                if isPlaying {
                    FreePlayer(card: card, hasSound: hasSound && !card.isSilent, openPage: openPage).id("\(card.id)-\(hasSound)")
                }
            }
            link {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.title).font(.headline).lineLimit(2)
                        if !card.facts.isEmpty { Text(card.facts).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    // Durdur düğmesinin yeri.
                    Color.clear.frame(width: StopButton.size + 8, height: 1)
                    PlayBadge()
                }
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 16)
                .frame(height: 70)
                .contentShape(.rect)
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
        .cardShape(26)
    }

    @ViewBuilder
    private func link(@ViewBuilder label: () -> some View) -> some View {
        switch card.source {
        case .youTube(let video, _): NavigationLink(value: WatchRequest(video: video, list: list), label: label)
        case .stream(let url): NavigationLink(value: PlayRequest(title: card.title, video: .direct(url), camera: card.camera), label: label)
        }
    }
}

private struct FreePlayer: View {
    let card: FreeCard
    let hasSound: Bool
    let openPage: (URL) -> Void
    @State private var isReady = false

    var body: some View {
        switch card.source {
        case .stream(let url):
            SilentChannel(
                item: MediaItem(id: card.id, kind: .live, name: card.title, categoryID: "ucretsiz", directURL: url),
                delay: PreviewSound.settling, hasSound: hasSound
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        case .youTube(let video, let start):
            ZStack {
                if isReady {
                    YouTubePlayer(
                        video: video, isMuted: !hasSound, showsControls: false, startsAt: start,
                        onFailure: { NotificationCenter.default.post(name: .channelPreviewFailed, object: card.id) },
                        openPage: openPage,
                        onEnd: { NotificationCenter.default.post(name: .channelPreviewFailed, object: card.id) },
                        onPlaying: { NotificationCenter.default.post(name: .previewStarted, object: card.id) })
                } else {
                    Color.clear
                }
            }
            .task {
                // Kaydırırken geçilen her videoya bağlanılmaz.
                if (try? await Task.sleep(for: .milliseconds(300))) != nil { isReady = true }
            }
        }
    }
}

extension FreeCard {
    static let films: [FreeCard] = {
        var seen = Set<String>()
        // Baştakiler her türden bir film, her gün başkası.
        return (FreeFilms.featured() + FreeFilms.groups.flatMap(\.films)).filter { seen.insert($0.id).inserted }.map { FreeCard($0) }
    }()

    static let live = unique(WebVideoList.live.filter { !WebVideoList.cameras.contains($0) }.flatMap(cards))

    /// Türkiye'nin kameraları başta.
    static let cameras = unique(
        WebVideoList.cameras.filter { $0.title == "Kameralar: Türkiye" }.flatMap(cards)
            + WebVideoList.cameras.filter { $0.title != "Kameralar: Türkiye" }.flatMap(cards))

    static let openChannels = unique(
        OpenChannelGroup.allCases.flatMap { group in group.channels.map { FreeCard($0, facts: group.rawValue) } })

    static func cards(_ list: WebVideoList) -> [FreeCard] {
        let isCamera = list.videos.allSatisfy { cameraIDs.contains($0.id) }
        return unique(list.videos.map { FreeCard($0, isCamera: isCamera) })
    }

    private static let cameraIDs = Set(WebVideoList.cameras.flatMap(\.videos).map(\.id))

    private static func unique(_ cards: [FreeCard]) -> [FreeCard] {
        var seen = Set<String>()
        return cards.filter { seen.insert($0.id).inserted }
    }
}

/// Listenin ilk satırı olarak kartlar.
struct FreeMixRow: View {
    let title: String
    let cards: [FreeCard]
    var isLive = false

    var body: some View {
        if cards.count > 1 {
            Section {
                FreeMix(title: title, cards: cards, isLive: isLive)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }
}
