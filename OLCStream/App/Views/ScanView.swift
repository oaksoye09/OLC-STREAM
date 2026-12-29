import AVFoundation
import StreamCore
import SwiftUI

/// "Tara" ekranına giden bağlantının değeri.
enum Scan: Hashable {
    case media(MediaKind)
    case cameras
    /// Keşfet: YouTube'daki resmi canlı yayınlar ve ücretsiz filmler.
    case discover
    /// Ana sayfa: kanallar, filmler, diziler ve Türkiye kameraları iç içe.
    case everything

    init(kind: MediaKind) { self = .media(kind) }
}

/// Taranan tek içerik.
private enum ScanItem {
    case media(MediaItem)
    case video(WebVideo, WebVideoList)
    case camera(TrafficCamera)

    var name: String {
        switch self {
        case .media(let item): item.name
        case .video(let video, _): video.name
        case .camera(let camera): camera.name
        }
    }

    var place: String {
        switch self {
        case .media: ""
        case .video(_, let list): list.title
        case .camera(let camera): camera.place
        }
    }
}

/// Araba radyosundaki tarama gibi: karışık içerikleri seçilen süre kadar, seçilmediyse on ikişer saniye gösterir.
struct ScanView: View {
    @Environment(AppModel.self) private var model
    let scan: Scan
    @State private var items: [ScanItem] = []
    @State private var isLoading = true
    @State private var index = 0
    /// Gösterilenin görüntüsü geldi mi. Süre o andan sonra işler.
    @State private var isPlaying = false
    @State private var progress = 0.0
    /// Kanal açılırken bağlantı bırakılır, çoğu hesap tek bağlantıya izin verir.
    @State private var isPaused = false

    @AppStorage(PreviewSound.cameraKey) private var camerasHaveSound = PreviewSound.isOnAtFirst
    @AppStorage(CardDurations.key) private var durations = CardDurations()
    /// Taramanın süresi bölümün kartlarıyla ortaktır.
    private var section: CardSection {
        switch scan {
        case .media(.live): .live
        case .media(.movie): .movie
        case .media(.series): .series
        case .cameras: .camera
        case .discover: .discover
        case .everything: .home
        }
    }
    private var chosenSeconds: Int { durations[section] }
    private var seconds: Double { chosenSeconds > 0 ? Double(chosenSeconds) : 12 }

    private static let sender = "tara"

    private struct Turn: Equatable {
        let index: Int
        let isPlaying: Bool
        let isPaused: Bool
        let seconds: Double
    }

    var body: some View {
        VStack(spacing: 24) {
            if items.indices.contains(index) {
                let item = items[index]
                picture(of: item)
                VStack(spacing: 6) {
                    Text(item.name).font(.title2.bold()).multilineTextAlignment(.center).lineLimit(3)
                    if case .media(let media) = item {
                        PlayingSourceLabel(item: media)
                    } else if !item.place.isEmpty {
                        Text(item.place).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    stayLink(item).mainButton()
                    Button(action: advance) {
                        Label("Geç", systemImage: "forward.end").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                }
                .controlSize(.large)
                .padding()
            } else if isLoading {
                ProgressView("Hazırlanıyor").frame(maxHeight: .infinity)
            } else {
                ContentUnavailableView("Taranacak içerik yok", systemImage: "tray")
            }
        }
        .weatherOnTop()
        .navigationTitle("Tara")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if scan == .cameras {
                PreviewSoundButton(isCamera: true)
                    // Oynatıcı yeni sesle baştan kurulur, süre onu bekler.
                    .onChange(of: camerasHaveSound) { isPlaying = false }
            }
            DurationMenu(cards: section)
        }
        .stopsRadio(keepsWeatherRow: true)
        .onAppear {
            // Alttaki sayfanın ön izlemesi bağlantısını bıraksın.
            NotificationCenter.default.post(name: .channelWillOpen, object: Self.sender)
            isPaused = false
            UIApplication.shared.isIdleTimerDisabled = true
            // Sessiz moddayken de ses gelsin.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        .onDisappear {
            isPaused = true
            isPlaying = false
            progress = 0
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { opening in
            // Kendi haberi, sayfa açıldıktan sonra ulaşır ve taramayı başlamadan durdururdu.
            if opening.object as? String != Self.sender { isPaused = true }
        }
        .task {
            let isFirst = items.isEmpty
            if isFirst { items = await pick() }
            isLoading = false
            // Yurt dışının listeleri yavaş gelir. Beklenmez, gelince sıradakilerin arasına karışır.
            if isFirst, scan == .cameras {
                let abroad = await camerasAbroad()
                let shown = min(index + 1, items.count)
                items = Array(items.prefix(shown)) + (Array(items.dropFirst(shown)) + abroad).shuffled()
            }
        }
        // Yayını kapalı kamera ya da kanal hata bildirmeyebilir, önünde beklenmez.
        .task(id: Wait(index: index, isWaiting: !isLoading && !isPlaying && !isPaused)) {
            guard !isLoading, !isPlaying, !isPaused, !items.isEmpty else { return }
            if (try? await Task.sleep(for: .seconds(8))) != nil { advance() }
        }
        .task(id: Turn(index: index, isPlaying: isPlaying, isPaused: isPaused, seconds: seconds)) {
            guard isPlaying, !isPaused else { return }
            // Süre değişince çubuk baştan dolar.
            progress = 0
            withAnimation(.linear(duration: seconds)) { progress = 1 }
            if (try? await Task.sleep(for: .seconds(seconds))) != nil { advance() }
        }
    }

    @ViewBuilder
    private func stayLink(_ item: ScanItem) -> some View {
        let label = Label("İzle", systemImage: "play.fill").frame(maxWidth: .infinity)
        switch item {
        case .media(let media): NavigationLink(value: media) { label }
        case .video(let video, let list): NavigationLink(value: WatchRequest(video: video, list: list)) { label }
        case .camera(let camera):
            if let stream = camera.stream {
                NavigationLink(value: PlayRequest(title: camera.name, video: .direct(stream), camera: camera)) { label }
            } else {
                NavigationLink(value: camera) { label }
            }
        }
    }

    private func picture(of item: ScanItem) -> some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if case .media(let media) = item {
                    Artwork(item: media).frame(width: 110, height: 110).clipShape(.rect(cornerRadius: 18))
                }
            }
            .overlay { if !isPaused { player(of: item).id(playerID(of: item)) } }
            .overlay { if !isPlaying { ProgressView().tint(.white).frame(maxHeight: .infinity, alignment: .bottom).padding() } }
            .overlay(alignment: .bottom) { ProgressView(value: progress).opacity(isPlaying ? 1 : 0) }
            .clipped()
    }

    /// Art arda gelen YouTube yayınları aynı oynatıcıda değişir, her birinde baştan kurulmaz.
    private func playerID(of item: ScanItem) -> String {
        if case .video(_, let list) = item { "youtube-\(isMuted(list))" } else { "\(index)" }
    }

    private func isMuted(_ list: WebVideoList) -> Bool { WebVideoList.cameras.contains(list) && !camerasHaveSound }

    @ViewBuilder
    private func player(of item: ScanItem) -> some View {
        switch item {
        case .media(let media) where media.kind == .live:
            SilentChannel(item: media, hasSound: true, yieldsToMusic: false, onReady: ready, onFailure: advance)
        case .media(let media):
            TitlePreview(item: media, hasSound: true, yieldsToMusic: false, onReady: ready, onFailure: advance)
        case .video(let video, let list):
            YouTubePlayer(
                video: video, isMuted: isMuted(list), showsControls: false, onFailure: advance, openPage: { _ in },
                onPlaying: ready
            )
        case .camera(let camera):
            if let stream = camera.stream {
                SilentChannel(
                    item: MediaItem(id: camera.id, kind: .live, name: camera.name, categoryID: "kamera", directURL: stream),
                    onReady: ready, onFailure: advance)
            } else {
                AsyncImage(url: camera.picture) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().onAppear(perform: ready)
                    } else if phase.error != nil {
                        Color.clear.onAppear(perform: advance)
                    }
                }
            }
        }
    }

    private struct Wait: Equatable {
        let index: Int
        let isWaiting: Bool
    }

    private func ready() { isPlaying = true }

    private func advance() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            isPlaying = false
            progress = 0
            if index + 1 < items.count {
                index += 1
            } else {
                items.shuffle()
                index = 0
            }
        }
    }

    /// Gizli ve kilitli kategoriler `catalog` içinde zaten yoktur.
    private func pick() async -> [ScanItem] {
        switch scan {
        case .media(let kind):
            return await media(kind, count: 60)
        case .everything:
            var mix = turkishCameras(10)
            for kind in MediaKind.allCases { mix += await media(kind, count: 25) }
            return mix.shuffled()
        case .cameras:
            return (turkishCameras(20) + CameraRegion.turkishViews.map(ScanItem.camera)).shuffled()
        case .discover:
            let live = WebVideoList.live.filter { !WebVideoList.cameras.contains($0) }
                .flatMap { list in list.videos.map { ScanItem.video($0, list) } }
            let films = FreeFilms.groups.flatMap { group in group.films.map { ScanItem.video($0.video, group.list) } }
            return (live.shuffled().prefix(30) + films.shuffled().prefix(30)).shuffled()
        }
    }

    private func media(_ kind: MediaKind, count: Int) async -> [ScanItem] {
        await model.loadIfNeeded(kind)
        guard let catalog = model.catalog(of: kind) else { return [] }
        if kind == .live { return catalog.channelMix(round: .random(in: 0..<1_000_000), count: count).map(ScanItem.media) }
        return catalog.sections.flatMap(\.items).shuffled().prefix(count).map(ScanItem.media)
    }

    private func turkishCameras(_ count: Int) -> [ScanItem] {
        WebVideoList.cameras.filter { $0.title == "Kameralar: Türkiye" }
            .flatMap { list in list.videos.map { ScanItem.video($0, list) } }
            .shuffled().prefix(count).map { $0 }
    }

    /// Rastgele üç yabancı bölge. Yurt dışında YouTube kullanılmaz, doğrudan yayınlar daha nettir.
    private func camerasAbroad() async -> [ScanItem] {
        let regions = CameraRegion.allCases.filter { $0 != .turkey }.shuffled().prefix(3)
        let direct = await withTaskGroup(of: [TrafficCamera].self) { group in
            for region in regions {
                group.addTask {
                    let all = (try? await CameraLists.shared.latest(region)) ?? []
                    return Array(all.shuffled().prefix(12))
                }
            }
            var found: [TrafficCamera] = []
            for await cameras in group { found += cameras }
            return found
        }
        return direct.map(ScanItem.camera)
    }
}
