import AVFoundation
import StreamCore
import SwiftUI

/// Çoklu ekrana giden bağlantının değeri.
struct MultiScreen: Hashable {}

/// Aynı anda 2 veya 4 kanal. Yalnızca seçili ekranın sesi açıktır.
struct MultiScreenView: View {
    @Environment(AppModel.self) private var model
    @State private var screen = ScreenShape.shared
    @AppStorage("cokluEkranSayisi") private var savedCount = 2
    @AppStorage(LiveSettings.controlSeconds) private var controlSeconds = LiveSettings.defaultControlSeconds
    @State private var screens = (0..<4).map { _ in ChannelScreen() }
    @State private var active: ChannelScreen.ID?
    @State private var choosing: ChannelScreen?
    @State private var showsControls = true
    /// Her dokunuşta artar, düğmelerin gizlenme süresini baştan başlatır.
    @State private var interactions = 0
    /// Ekran açılınca başlayacak kanallar.
    var channels: [MediaItem] = []

    private var isLandscape: Bool { screen.isLandscape }
    private var count: Int { savedCount == 4 ? 4 : 2 }

    var body: some View {
        GeometryReader { space in
            let columns = isLandscape || count == 4 ? 2 : 1
            let rows = count / columns
            let spacing = 2.0
            let width = (space.size.width - spacing * Double(columns - 1)) / Double(columns)
            let height = min(width * 9 / 16, (space.size.height - spacing * Double(rows - 1)) / Double(rows))
            VStack(spacing: spacing) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<columns, id: \.self) { column in
                            cell(screens[row * columns + column]).frame(width: width, height: height)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Kanalların düğmeleri üstte olduğu için yer seçilmediyse altta durur.
        .overlay { PlacedClockWeather(usual: .bottom) }
        .background { Color.black.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .navigationTitle(tr("Çoklu ekran"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu(tr("Ekran sayısı"), systemImage: count == 4 ? "square.grid.2x2" : "rectangle.split.1x2") {
                Picker(tr("Ekran sayısı"), selection: $savedCount) {
                    Label(tr("2 kanal"), systemImage: "rectangle.split.1x2").tag(2)
                    Label(tr("4 kanal"), systemImage: "square.grid.2x2").tag(4)
                }
                PictureRatioPicker().pickerStyle(.menu)
            }
            .toggleStyle(.automatic)
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(isLandscape && !showsControls ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(isLandscape)
        .persistentSystemOverlays(isLandscape ? .hidden : .automatic)
        .stopsRadio()
        .measuresScreen()
        .sheet(item: $choosing) { screen in
            ChannelPicker { open($0, on: screen) }
        }
        .task {
            NotificationCenter.default.post(name: .channelWillOpen, object: nil)
            await model.loadIfNeeded(.live)
            guard !channels.isEmpty, screens.allSatisfy({ $0.channel == nil }) else { return }
            if channels.count > 2 { savedCount = 4 }
            for (screen, channel) in zip(screens, channels) { open(channel, on: screen) }
            select(screens[0])
        }
        .onChange(of: savedCount) {
            for screen in screens.dropFirst(count) { screen.close() }
            if !screens.prefix(count).contains(where: { $0.id == active }) { select(screens.first { $0.channel != nil }) }
        }
        .task(id: interactions) {
            try? await Task.sleep(for: .seconds(controlSeconds))
            if !Task.isCancelled, !SpokenControls.stay { withAnimation { showsControls = false } }
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .AVPlayerItemFailedToPlayToEndTime)
                .receive(on: DispatchQueue.main)
        ) { notification in
            let item = notification.object as? AVPlayerItem
            for screen in screens where screen.channel != nil { screen.playback.streamEnded(item) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            for screen in screens { screen.playback.enteredBackground() }
        }
        .onDisappear {
            for screen in screens { screen.close() }
        }
    }

    @ViewBuilder
    private func cell(_ screen: ChannelScreen) -> some View {
        if let channel = screen.channel {
            let isActive = screen.id == active
            ZStack {
                Color.black
                PictureFrame { screen.playback.player.currentItem?.presentationSize ?? .zero } content: {
                    PreviewLayer(player: screen.playback.player)
                }
                if let embedded = screen.playback.embedded {
                    PictureFrame { embedded.videoSize } content: { EmbeddedSurface(playback: embedded) }
                }
                switch screen.playback.phase {
                case .opening: ProgressView().tint(.white)
                case .failed: Text(tr("Kanal açılamadı")).font(.footnote).foregroundStyle(.white)
                case .playing, .paused: EmptyView()
                }
            }
            .contentShape(.rect)
            .onTapGesture {
                if isActive, showsControls {
                    withAnimation { showsControls = false }
                } else {
                    select(screen)
                }
            }
            .overlay(alignment: .top) {
                if showsControls { controls(of: screen, channel: channel, isActive: isActive).transition(.opacity) }
            }
            .overlay { if isActive { Rectangle().strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false) } }
            .clipped()
            .onChange(of: screen.playback.phase) { _, phase in
                if case .failed = phase { openNextSource(on: screen) }
            }
            .task(id: "\(screen.stream?.id ?? "")-\(screen.playback.phase == .playing)") { await leaveNotice(on: screen) }
            .accessibilityElement(children: .contain)
            .countsWatching(isActive ? .live : nil, name: channel.name) { screen.playback.phase == .playing }
            .accessibilityLabel(isActive ? tr("\(channel.shownName), sesi açık") : channel.shownName)
        } else {
            Button { choosing = screen } label: {
                Label(tr("Kanal seç"), systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Renk üst çubuğun altına uzarsa çubuğun camı açık ve koyu arasında gidip gelebilir.
                    .background(Color(white: 0.12), ignoresSafeAreaEdges: [])
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func controls(of screen: ChannelScreen, channel: MediaItem, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: isActive ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.caption)
            VStack(alignment: .leading, spacing: 0) {
                Text(channel.shownName).font(.caption.bold()).lineLimit(1)
                if let source = screen.stream.flatMap({ model.sourceName(of: $0) }) { Text(source).font(.caption2).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button(tr("Kanalı değiştir"), systemImage: "list.bullet") { choosing = screen }.frame(width: 40, height: 40)
            Button(tr("Kanalı kapat"), systemImage: "xmark") {
                screen.close()
                if isActive { select(screens.prefix(count).first { $0.channel != nil }) }
            }
            .frame(width: 40, height: 40)
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
    }

    /// Sesi yalnızca bu ekrana verir.
    private func select(_ screen: ChannelScreen?) {
        active = screen?.id
        for other in screens { other.playback.isMuted = other.id != active }
        interactions += 1
        withAnimation { showsControls = true }
    }

    private func open(_ channel: MediaItem, on screen: ChannelScreen) {
        screen.failed = []
        screen.channel = channel
        select(screen)
        start(channel, on: screen)
    }

    /// Çoğu hesap tek bağlantıya izin verir, bu yüzden önce öbür ekranlarda kullanılmayan hesap seçilir.
    private func start(_ channel: MediaItem, on screen: ChannelScreen) {
        let busy = Set(screens.filter { $0.id != screen.id && $0.channel != nil }.compactMap { $0.stream?.sourceID })
        let left = model.streamHistory.ranked(model.variants(of: channel)).filter { !screen.failed.contains($0.id) }
        // Az önce yayını olmadığı görülen hesaplar sona kalır.
        let onAir = left.filter { !OffAirScreen.isKnown($0.id) }
        let choice = (onAir.isEmpty ? left : onAir).first { stream in stream.sourceID.map { !busy.contains($0) } ?? true } ?? onAir.first ?? left.first
        guard let choice else { return }
        screen.stream = choice
        if choice.addonID != nil {
            screen.playback.open { [model] in try await model.resolvedLiveURL(for: choice) }
        } else if let url = model.liveURL(for: choice) {
            screen.playback.open(url, raw: model.rawLiveURL(for: choice))
        }
    }

    /// Hesap "yayın kapalı" ekranı veriyorsa aynı kanalın öteki hesabına geçer. Başka hesap yoksa olduğu yerde kalır.
    private func leaveNotice(on screen: ChannelScreen) async {
        guard screen.playback.phase == .playing, let stream = screen.stream else { return }
        for wait in [Duration.milliseconds(400), .seconds(1.5), .seconds(1.5), .seconds(4)] {
            guard (try? await Task.sleep(for: wait)) != nil else { return }
            let look = await screen.playback.look()
            guard !Task.isCancelled else { return }
            if look?.isNotice == true {
                OffAirScreen.mark(stream.id)
                return openNextSource(on: screen)
            }
        }
    }

    private func openNextSource(on screen: ChannelScreen) {
        guard let channel = screen.channel, let stream = screen.stream else { return }
        screen.failed.insert(stream.id)
        start(channel, on: screen)
    }
}

/// Çoklu ekranın bir gözü.
@MainActor
@Observable
private final class ChannelScreen: Identifiable {
    nonisolated let id = UUID()
    let playback = LivePlayback()
    var channel: MediaItem?
    /// Kanalın oynatılan hesabı.
    var stream: MediaItem?
    @ObservationIgnored var failed: Set<String> = []

    func close() {
        playback.stop()
        channel = nil
        stream = nil
    }
}

private struct ChannelPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let select: (MediaItem) -> Void

    var body: some View {
        let catalog = model.catalog(of: .live)
        let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        NavigationStack {
            List {
                if isSearching {
                    rows(catalog?.search(query) ?? [])
                } else {
                    let favorites = model.favorites.filter { $0.kind == .live }
                    if !favorites.isEmpty { Section(tr("Favori kanallar")) { rows(favorites) } }
                    if !model.recents.isEmpty { Section(tr("Son izlenenler")) { rows(Array(model.recents.prefix(6))) } }
                    Section(tr("Kategoriler")) {
                        ForEach(catalog?.sections ?? []) { section in
                            NavigationLink {
                                List { rows(section.items) }
                                    .navigationTitle(section.category.shownName)
                                    .navigationBarTitleDisplayMode(.inline)
                            } label: {
                                CountRow(title: section.category.shownName, count: section.items.count)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: tr("Kanal ara"))
            .autocorrectionDisabled()
            .navigationTitle(tr("Kanal seç"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Vazgeç")) { dismiss() } } }
        }
    }

    private func rows(_ channels: [MediaItem]) -> some View {
        ForEach(channels) { channel in
            Button {
                select(channel)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Artwork(item: channel).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.shownName).foregroundStyle(Color.primary).lineLimit(2)
                        SourceLabel(item: channel)
                    }
                }
            }
        }
    }
}
