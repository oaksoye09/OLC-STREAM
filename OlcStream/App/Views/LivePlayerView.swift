import AVKit
import StreamCore
import SwiftUI

/// Canlı kanal ekranı. Dikeyde görüntünün altında aynı kategorinin kanalları durur.
/// Kaydırarak ses ve parlaklık kapalıysa yukarı veya aşağı kaydırmak sonraki ya da önceki kanala geçer.
struct LivePlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(Notifier.self) private var notifier
    @State private var screen = ScreenShape.shared
    @AppStorage(PlayerEngine.storageKey) private var engine = ""
    @AppStorage(LiveSettings.hidesFirstFrames) private var hidesFirstFrames = false
    @AppStorage(LiveSettings.controlSeconds) private var controlSeconds = LiveSettings.defaultControlSeconds
    @State private var channel: MediaItem
    /// Açık kanalın oynatılan hesabı. Aynı kanal birden fazla hesapta bulunabilir.
    @State private var stream: MediaItem
    @State private var failedStreams: Set<String> = []
    /// Bu açılışta çok takıldığı için bırakılan yayınlar.
    @State private var slowStreams: Set<String> = []
    @State private var isAutomatic = true
    /// Kanala basıldığı an. Görüntü gelince yayının hızı bununla ölçülür.
    @State private var openedAt: ContinuousClock.Instant?
    /// Kanalın en son değiştirildiği an.
    @State private var switchedAt: ContinuousClock.Instant?
    @State private var race: Task<Void, Never>?
    @State private var playback = LivePlayback()
    @State private var landscape = LandscapeStart()
    @State private var pictureInPicture = PictureInPicture()
    @State private var channels: [MediaItem]
    @State private var categoryName: String?
    @State private var programmes: [Programme] = []
    @AppStorage(PauseInfo.enabledKey) private var showsPauseInfo = true
    @AppStorage(PlayerLevels.enabledKey) private var changesLevels = true
    @Enhancement private var enhancement
    #if DEBUG
    /// Derleme işi pencereyi dokunmadan açar.
    @State private var isEnhancing = UserDefaults.standard.bool(forKey: "iyilestirmePenceresi")
    #else
    @State private var isEnhancing = false
    #endif
    @State private var showsControls = true
    /// Temiz açılışta görüntünün ilk anları örtülür.
    @State private var isCovered = false
    @State private var held: HeldPicture?
    @State private var showsChannelPanel = false
    @State private var choosesTV = false
    @State private var showsSettings = false
    /// Görüntünün üstünde dokunulan yazının ayarı.
    @State private var quick: QuickSetting?
    /// Pencere açılırkenki kod çözücü ve kararlılık. Değiştiyse yayın yeniden açılır.
    @State private var tuning = ""
    @State private var isMissing = false
    /// Kanalın hiçbir hesabında yayın yok.
    @State private var isOffAir = false
    /// Yayın bulunamadığı için art arda kendiliğinden geçilen kanal sayısı.
    @State private var skips = 0
    private static let maximumSkips = 10
    /// Her dokunuşta artar, denetimlerin gizlenme süresini baştan başlatır.
    @State private var interactions = 0

    /// Listenin üstünde açıldıysa açık kanalı listeye bildirir.
    private let follows: Binding<MediaItem?>?
    /// Canlı sekmesinin ilk sayfasında. Sayfanın üst tuşları ve alttaki sekmeler yerinde kalır.
    private let isRoot: Bool
    /// Canlı'nın ilk sayfasında seçilen ekran tasarımı.
    private let design: ScreenDesign

    init(item: MediaItem, follows: Binding<MediaItem?>? = nil, isRoot: Bool = false, design: ScreenDesign = .standard) {
        self.design = design
        self.follows = follows
        self.isRoot = isRoot
        _channel = State(initialValue: item)
        _stream = State(initialValue: item)
        _channels = State(initialValue: [item])
    }

    /// Telefon yatayken ya da tam ekran düğmesiyle dikken görüntü bütün ekranı kaplar.
    private var isFullscreen: Bool { screen.isFull }
    private var isUpright: Bool { !screen.isLandscape }
    /// Standart ve Mozaik'te görüntü çerçevelidir, ötekilerde kenardan kenara uzanır.
    private var isFramed: Bool { !isFullscreen && (design == .standard || design == .mosaic) }

    private struct HeldWatch: Equatable {
        let picture: UUID?
        let phase: LivePlayback.Phase
    }

    private struct Watch: Equatable {
        let stream: String
        let phase: LivePlayback.Phase
        let stalls: Int
    }

    private struct Playing: Equatable {
        let stream: String
        let isPlaying: Bool
    }

    // Zincir dört parça: tek parça olunca derleyici çözemiyor.
    private var page: some View {
        VStack(spacing: 0) {
            VideoBox(fillsSpace: isFullscreen) { video }.framedVideo(isFramed)
            if !isFullscreen {
                // Listenin üstünde açıldıysa altında zaten o liste durur.
                if follows == nil { ChannelList(channels: channels, current: channel, select: play).padding(.top, 8) }
            }
        }
        .background { if isFullscreen { Color.black.ignoresSafeArea() } }
        .ignoresSafeArea(edges: isFullscreen ? .all : [])
        .navigationTitle(isRoot ? MediaKind.live.title : channel.shownName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isRoot {
                sourcePicker
                FavoriteButton(item: channel)
            }
        }
        .toolbar(isRoot && !isFullscreen ? .automatic : .hidden, for: .tabBar)
        .toolbar(isFullscreen || isRoot ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(isFullscreen)
        .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        .sensoryFeedback(.selection, trigger: channel.id)
        .stopsRadio(hidesTabBar: !isRoot || isFullscreen)
        .measuresScreen(follows == nil)
        .onAppear { if follows == nil { landscape.begin() } }
        .onChange(of: follows?.wrappedValue) { _, chosen in
            guard let chosen, chosen.id != channel.id else { return }
            play(chosen)
            updateChannels()
        }
        .sheet(isPresented: $showsSettings) { settingsPage }
        .sheet(item: $quick, onDismiss: { if tuning != Self.tuning { openStream(stream) } }) { quickPage($0) }
        .sendsToTV(isChoosing: $choosesTV, usesEmbedded: { playback.embedded != nil }) { openStream(stream) }
    }

    private var opening: some View {
        page
        .task {
            playback.sendsToTV = true
            NotificationCenter.default.post(name: .channelWillOpen, object: nil)
            // M3U favorisi açıldığında adres için listenin yüklenmiş olması gerekir.
            if channel.addonID == nil, model.liveURL(for: channel) == nil { await model.loadIfNeeded(.live) }
            // Sayfa geçişi bitmeden başlayan yayın geçişi takar. Görüntünün yeri o sırada hazırdır.
            if follows != nil, !isRoot { try? await Task.sleep(for: .seconds(0.35)) }
            guard !Task.isCancelled else { return }
            open(channel)
            updateChannels()
            await model.loadIfNeeded(.live)
            updateChannels()
        }
        .task(id: channel.id) {
            programmes = []
            await notifier.loadReminders()
            // Kanallar hızla geçilirken her biri için yayın akışı istenmez.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            while !Task.isCancelled {
                programmes = await model.programmes(for: stream)
                // Program bitince, en geç on beş dakikada bir akış yenilenir.
                let next = programmes.map(\.end).filter { $0 > .now }.min() ?? .distantFuture
                try? await Task.sleep(for: .seconds(min(max(next.timeIntervalSinceNow + 5, 60), 15 * 60)))
            }
        }
        .onChange(of: playback.phase) { _, phase in
            if case .failed = phase { openNextSource() }
            if phase == .playing, let start = openedAt {
                openedAt = nil
                let duration = start.duration(to: .now) / .seconds(1)
                model.updateStreamHistory { $0.opened(stream, after: duration) }
                // Bilgi çubuğunun süresi görüntü gelince başlar, yayının ölçüleri de o zaman bellidir.
                revealControls()
            }
        }
        .onChange(of: ConnectionState.shared.isOffline) { _, isOffline in
            if !isOffline { reopenAfterOutage() }
        }
        .onChange(of: playback.stalls) { old, stalls in
            guard stalls.count > old.count else { return }
            model.updateStreamHistory { $0.stalled(stream) }
            if stalls.filter({ $0.timeIntervalSinceNow > -60 }).count >= 3 { leaveSlowSource() }
        }
    }

    private var watched: some View {
        opening
        .task(id: HeldWatch(picture: held?.id, phase: playback.phase)) {
            guard held != nil else { return }
            switch playback.phase {
            // Oynatıcı ilk kareden biraz önce haber verir.
            case .playing: try? await Task.sleep(for: .milliseconds(300))
            // Açılmayan kanalda önceki kanalın görüntüsü takılı kalmasın.
            case .opening, .paused: try? await Task.sleep(for: .seconds(8))
            case .failed: break
            }
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.3)) { held = nil } }
        }
        .task(id: Watch(stream: stream.id, phase: playback.phase, stalls: playback.stalls.count)) {
            if playback.phase == .opening, !playback.stalls.isEmpty {
                // Takılan görüntü kısa sürede dönmüyor.
                try? await Task.sleep(for: .seconds(8 + LiveSettings.bufferSeconds))
                if !Task.isCancelled { leaveSlowSource() }
            } else if playback.phase == .opening, openedAt != nil {
                // Uzun süre açılmayan yayın beklenmez, aynı kanalın sıradaki yayını denenir.
                try? await Task.sleep(for: .seconds(6 + LiveSettings.bufferSeconds))
                if !Task.isCancelled { leaveSlowSource() }
            } else if playback.phase == .playing {
                // Görüntünün boyu ilk saniyelerde belli olmayabilir.
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                let height = facts.height
                model.updateStreamHistory { $0.showed(stream, height: height) }
                try? await Task.sleep(for: .seconds(3 * 60))
                guard !Task.isCancelled, !OffAirScreen.isKnown(stream.id) else { return }
                model.updateStreamHistory { $0.playedWell(stream) }
                // Sonradan yine takılırsa önce bırakılan yayınlara da dönülebilir.
                slowStreams = []
                failedStreams = []
            }
        }
        .task(id: Playing(stream: stream.id, isPlaying: playback.phase == .playing)) { await watchPicture() }
    }

    var body: some View {
        watched
        .modifier(OffAirSkip(
            channel: channel.id, isOffAir: isOffAir, isPlaying: playback.phase == .playing, canSkip: canSkip,
            skip: stepToOnAir, found: { skips = 0 }))
        .countsWatching(.live, name: channel.name) { playback.phase == .playing }
        .task(id: playback.phase) {
            guard hidesFirstFrames else { return isCovered = false }
            if playback.phase == .opening {
                isCovered = true
            } else if playback.phase == .playing {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { isCovered = false }
            }
        }
        .onChange(of: engine) { openStream(stream) }
        // Pencere düğmeye bağlıdır, düğmeler gizlenirse o da kapanırdı.
        .task(id: interactions + (isEnhancing ? 1_000_000 : 0)) {
            try? await Task.sleep(for: .seconds(controlSeconds))
            guard !Task.isCancelled, !showsChannelPanel, !isEnhancing, !SpokenControls.stay else { return }
            withAnimation { showsControls = false }
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .AVPlayerItemFailedToPlayToEndTime)
                .receive(on: DispatchQueue.main)
        ) { notification in
            playback.streamEnded(notification.object as? AVPlayerItem)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            playback.enteredBackground()
        }
        .onDisappear {
            screen.fillsPortrait = false
            race?.cancel()
            playback.stop()
        }
    }

    /// Yayın yok ekranını, donmuş ve siyah görüntüyü arar.
    private func watchPicture() async {
        guard playback.phase == .playing else { return }
        // İlk kare boş gelebilir, bu yüzden birkaç kez bakılır.
        // Yayın sonradan da kesilebilir, bu yüzden arada bir yine bakılır.
        // Siyah görüntü birkaç saniyede anlaşılsın diye ilk bakışlar sıktır.
        var waits = [Duration.milliseconds(400), .seconds(1.5), .seconds(1.5), .seconds(4), .seconds(4), .seconds(5)].makeIterator()
        var looks = 0
        var misses = 0
        var frames: [[UInt8]] = []
        var fillers: [OffAir.Filler] = []
        while true {
            guard (try? await Task.sleep(for: waits.next() ?? .seconds(60))) != nil, !TVOutput.shared.isOn else { return }
            let seen = await playback.look()
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { continue }
            looks += 1
            guard let look = seen else {
                misses += 1
                // Oynatıcı çalışıyor ama kare vermiyor. mpv, MDK ve AetherEngine'in kareleri okunamaz, onlar sayılmaz.
                if misses == 3, looks == 3, playback.canLook { return leaveStillSource(isBlack: false, isEmpty: true) }
                continue
            }
            fillers = fillers.suffix(3) + [look.filler]
            if look.isNotice || OffAir.isFiller(fillers) { return leaveOffAirSource() }
            frames = frames.suffix(3) + [look.gray]
            if frames.count >= 3, frames.suffix(3).allSatisfy(OffAir.isBlack) { return leaveStillSource(isBlack: true) }
            if looks >= 6, OffAir.isStill(frames) { return leaveStillSource(isBlack: OffAir.isBlack(look.gray)) }
        }
    }

    // MARK: - Kanal geçişi

    private var programme: Programme? {
        programmes.first { $0.start <= .now && .now < $0.end }
    }

    /// Durdurunca programın adı, üstünde kanal.
    private var paused: PlayingTitle {
        guard let programme else { return PlayingTitle(title: channel.shownName) }
        return PlayingTitle(title: programme.title, episode: channel.shownName)
    }

    private func updateChannels() {
        let catalog = model.catalog(of: .live)
        var around = catalog?.channels(around: channel) ?? []
        // Önceki ve sonraki kanal listede görünen sırayla gelir.
        if let group = catalog?.liveSections.first(where: { $0.channels.first?.id == around.first?.id }) {
            around = FilmChannelOrder.shared.arranged(group)
        }
        channels = around.isEmpty ? [channel] : around
        categoryName = catalog?.section(containing: channel)?.category.name
    }

    private func play(_ next: MediaItem) {
        revealControls()
        guard next.id != channel.id else { return }
        skips = 0
        holdPicture()
        channel = next
        follows?.wrappedValue = next
        open(next)
    }

    /// Hızla geçilirken ilk tutulan görüntü kalır, arada yenisi gelmemiştir.
    private func holdPicture() {
        guard playback.phase == .playing, !TVOutput.shared.isOn else { return }
        let size = playback.embedded?.videoSize ?? playback.player.currentItem?.presentationSize ?? .zero
        held = HeldPicture(of: playback.embedded?.view ?? pictureInPicture.screen, videoSize: size)
    }

    private func open(_ channel: MediaItem) {
        failedStreams = []
        slowStreams = []
        let variants = model.variants(of: channel)
        isAutomatic = model.streamHistory.chosen(among: variants) == nil
        model.markWatched(channel)
        race?.cancel()
        let isFlicking = switchedAt.map { ContinuousClock.now - $0 < .milliseconds(700) } ?? false
        switchedAt = .now
        // Az önce yayını olmadığı görülen kaynaklara, başkası varken sorulmaz.
        let onAir = rankedVariants.filter { !OffAirScreen.isKnown($0.id) }
        let ranked = onAir.isEmpty ? rankedVariants : onAir
        let best = ranked.first ?? channel
        guard isAutomatic, ranked.count > 1, !model.streamHistory.isKnownFast(best) else { return openStream(best) }
        // Hızlısı henüz bilinmiyor: hesaplara aynı anda sorulur, ilk yanıt veren açılır.
        playback.stop()
        openedAt = nil
        isMissing = false
        isOffAir = false
        race = Task {
            // Kanallar hızla geçilirken her biri için sorulmaz.
            if isFlicking { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            let fastest = await model.fastestStream(among: ranked)
            if !Task.isCancelled { openStream(fastest ?? best) }
        }
    }

    /// Yayın açılmadıysa aynı kanalın sıradaki kalitesini veya hesabını dener.
    private func openNextSource() {
        // İnternet yokken hiçbir kaynak açılmaz, kaynaklar bozuk sayılmaz.
        guard !ConnectionState.shared.isOffline else { return }
        failedStreams.insert(stream.id)
        model.updateStreamHistory { $0.failed(stream) }
        let left = rankedVariants.filter { !failedStreams.contains($0.id) }
        if let next = left.first(where: { !slowStreams.contains($0.id) }) ?? left.first { return openStream(next) }
        guard channels.count > 1 else { return }
        let failed = channel.id
        Task {
            guard await Connection.isOnline(), channel.id == failed, case .failed = playback.phase else { return }
            for variant in model.variants(of: channel) { OffAirScreen.mark(variant.id) }
            isOffAir = true
        }
    }

    /// İnternet gelince kesilen kanal kendiliğinden yeniden açılır.
    private func reopenAfterOutage() {
        guard !isMissing, playback.phase != .playing, playback.phase != .paused, !TVOutput.shared.isOn else { return }
        failedStreams = []
        openStream(stream)
    }

    /// Çok takılan yayından aynı kanalın başka yayınına geçer. Hepsi denendiyse açık olanda kalır.
    private func leaveSlowSource() {
        guard isAutomatic, !TVOutput.shared.isOn else { return }
        let tried = failedStreams.union(slowStreams).union([stream.id])
        guard let next = rankedVariants.first(where: { !tried.contains($0.id) && !OffAirScreen.isKnown($0.id) }) else { return }
        if let start = openedAt {
            let duration = start.duration(to: .now) / .seconds(1)
            model.updateStreamHistory { $0.opened(stream, after: duration) }
        }
        slowStreams.insert(stream.id)
        openStream(next)
    }

    /// "Yayın yok" ekranı veren yayından aynı kanalın yayını olan kaynağına geçer. Hiçbirinde yoksa olduğu yerde kalır.
    private func leaveOffAirSource() {
        OffAirScreen.mark(stream.id)
        model.updateStreamHistory { $0.wentOffAir(stream) }
        // Elle seçilen hesapta da yayın yoksa beklenmez. Seçim durur, sonraki açılışta yine önce o denenir.
        guard let next = rankedVariants.first(where: { !failedStreams.contains($0.id) && !OffAirScreen.isKnown($0.id) }) else {
            return isOffAir = true
        }
        openStream(next)
    }

    /// Donmuş, siyah ya da sabit resimli yayın. Siyah görüntü önce başka oynatıcıyla denenir. Sabit resim müzik kanalı olabilir,
    /// bu yüzden yalnızca başka kaynak varsa bırakılır.
    private func leaveStillSource(isBlack: Bool, isEmpty: Bool = false) {
        if isBlack || isEmpty, playback.retryWithAnother() {
            openedAt = .now
            return
        }
        let tried = failedStreams.union(slowStreams).union([stream.id])
        guard isAutomatic,
            let next = rankedVariants.first(where: { !tried.contains($0.id) && !OffAirScreen.isKnown($0.id) })
        else {
            if isBlack {
                OffAirScreen.mark(stream.id)
                isOffAir = true
            }
            return
        }
        slowStreams.insert(stream.id)
        model.updateStreamHistory { $0.wentOffAir(stream) }
        openStream(next)
    }

    /// Elle kaynak seçilmediyse yayını olmadığı görülenler sona kalır.
    private var rankedVariants: [MediaItem] {
        let ranked = model.streamHistory.ranked(model.variants(of: channel))
        guard isAutomatic else { return ranked }
        return ranked.filter { !OffAirScreen.isKnown($0.id) } + ranked.filter { OffAirScreen.isKnown($0.id) }
    }

    private func openStream(_ item: MediaItem) {
        race?.cancel()
        isOffAir = false
        stream = item
        openedAt = .now
        if item.addonID != nil {
            isMissing = false
            playback.open { [model] in try await model.resolvedLiveURL(for: item) }
        } else if let url = model.liveURL(for: item) {
            isMissing = false
            playback.open(url, raw: model.rawLiveURL(for: item))
        } else {
            isMissing = true
        }
    }

    private var sourcePicker: some View {
        Button(tr("Kalite, kaynak ve oynatıcı"), systemImage: "antenna.radiowaves.left.and.right") { showsSettings = true }
    }

    /// Ayrı sayfadır, görüntünün üstündeki düğmeler gizlenince kapanmaz.
    private var settingsPage: some View {
        NavigationStack {
            List {
                let variants = model.variants(of: channel)
                if variants.count > 1 {
                    Section {
                        NavigationLink { sourceList } label: {
                            LabeledContent {
                                Text(isAutomatic ? tr("Otomatik") : model.sourceName(of: stream) ?? stream.name).lineLimit(1)
                            } label: {
                                Label(tr("Kalite ve kaynak"), systemImage: "antenna.radiowaves.left.and.right")
                            }
                        }
                    }
                }
                trackPickers
                if model.liveAccounts.count > 1 {
                    Section {
                        NavigationLink { AccountCompareView() } label: {
                            Label(AccountCompareView.title, systemImage: "chart.bar.xaxis")
                        }
                    }
                }
                Section {
                    EnginePicker()
                    PictureRatioLink(isSystemPlayer: false)
                    StabilityPicker()
                    ControlTimePicker()
                }
                Section {
                    Toggle(PauseInfo.liveLabel, isOn: $showsPauseInfo)
                    Toggle(PlayerLevels.label, isOn: $changesLevels)
                }
                reminders
            }
            .navigationTitle(tr("Ayarlar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { showsSettings = false } }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ setting: QuickSetting) {
        revealControls()
        switch setting {
        case .enhancement: isEnhancing = true
        case .channels where isFullscreen: withAnimation { showsChannelPanel = true }
        default:
            tuning = Self.tuning
            quick = setting
        }
    }

    private static var tuning: String {
        "\(VideoDecoder.current) \(Deinterlacing.current) \(LiveSettings.bufferSeconds) \(LiveSettings.isOn(LiveSettings.opensFast, default: true))"
    }

    @ViewBuilder
    private func quickPage(_ setting: QuickSetting) -> some View {
        if setting == .weather {
            WeatherView()
        } else {
            NavigationStack {
                quickContent(setting)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(tr("Bitti")) { quick = nil } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func quickContent(_ setting: QuickSetting) -> some View {
        switch setting {
        case .engine:
            List { EnginePicker().pickerStyle(.inline).labelsHidden() }.navigationTitle(tr("Oynatıcı"))
        case .source:
            sourceList
        case .channels:
            ChannelList(channels: channels, current: channel, select: play).navigationTitle(categoryName ?? tr("Kanallar"))
        case .programmes:
            List { reminders }
                .overlay {
                    if !programmes.contains(where: { $0.start > .now }) {
                        ContentUnavailableView(tr("Sıradaki program bilinmiyor"), systemImage: "calendar")
                    }
                }
                .navigationTitle(tr("Yayın akışı"))
        case .video:
            DecoderPickers().navigationTitle(tr("Video"))
        case .audio:
            List { trackPickers }.navigationTitle(tr("Ses ve altyazı"))
        case .stability:
            List { StabilityPicker().pickerStyle(.inline).labelsHidden() }.navigationTitle(tr("Oynatma kararlılığı"))
        case .enhancement, .weather:
            EmptyView()
        }
    }

    /// Yayında tek ses varsa veya altyazı yoksa bu da yazılır, düğme aranmasın.
    private var trackPickers: some View {
        let audio = playback.audioTracks
        let subtitles = playback.subtitles
        return Section {
            if audio.count > 1 {
                Picker(tr("Ses"), selection: Binding(
                    get: { audio.first(where: \.isSelected)?.id ?? "" }, set: { playback.chooseAudio($0) })
                ) {
                    if !audio.contains(where: \.isSelected) { Text(tr("Seçilmedi")).tag("") }
                    ForEach(audio) { Text($0.name).tag($0.id) }
                }
            } else {
                LabeledContent(tr("Ses"), value: tr("Tek ses"))
            }
            if subtitles.isEmpty {
                LabeledContent(tr("Altyazı"), value: tr("Yok"))
            } else {
                Picker(tr("Altyazı"), selection: Binding(
                    get: { subtitles.first(where: \.isSelected)?.id ?? "" }, set: { playback.chooseSubtitle($0.isEmpty ? nil : $0) })
                ) {
                    Text(tr("Kapalı")).tag("")
                    ForEach(subtitles) { Text($0.name).tag($0.id) }
                }
            }
        } footer: {
            if audio.count > 1 || !subtitles.isEmpty { Text(tr("Seçtiğin dil sonraki kanallarda da aranır.")) }
        }
    }

    @ViewBuilder
    private var reminders: some View {
        let upcoming = programmes.filter { $0.start > .now }
        if !upcoming.isEmpty {
            Section(tr("Başlayınca hatırlat")) {
                ForEach(upcoming, id: \.self) { programme in
                    Toggle(
                        "\(programme.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))) \(programme.title)",
                        isOn: Binding(
                            get: { notifier.hasReminder(programme, on: channel) },
                            set: { _ in Task { await notifier.toggleReminder(programme, on: channel) } }))
                }
            }
        }
    }

    /// Yayınlar arka arkaya denenebilsin diye seçince kapanmaz.
    private var sourceList: some View {
        let variants = model.variants(of: channel)
        let names = self.names(of: variants)
        return List {
            sourceRow(tr("Otomatik (en iyi çalışan)"), isChosen: isAutomatic) { choose(nil, among: variants) }
            ForEach(variants.indices, id: \.self) { index in
                let variant = variants[index]
                let isPlaying = variant.id == stream.id
                // Otomatikte hangisinin çaldığı da görünür.
                sourceRow(names[index], isChosen: !isAutomatic && isPlaying, isPlaying: isAutomatic && isPlaying) {
                    choose(variant, among: variants)
                }
            }
        }
        .navigationTitle(tr("Kalite ve kaynak"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sourceRow(
        _ name: String, isChosen: Bool, isPlaying: Bool = false, choose: @escaping () -> Void
    ) -> some View {
        Button(action: choose) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    if isPlaying { Text(tr("Şu an oynayan")).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ choice: MediaItem?, among variants: [MediaItem]) {
        model.updateStreamHistory { $0.choose(choice, among: variants) }
        isAutomatic = choice == nil
        failedStreams = []
        slowStreams = []
        if let choice { openStream(choice) }
    }

    /// Aynı hesapta aynı adla duran yayınlar numarayla ayrılır.
    private func names(of variants: [MediaItem]) -> [String] {
        let names = variants.map { [model.sourceName(of: $0), $0.name].compactMap { $0 }.joined(separator: ": ") }
        return names.indices.map { index in
            let name = names[index]
            guard names.filter({ $0 == name }).count > 1 else { return name }
            return "\(name) (\(names[...index].filter { $0 == name }.count))"
        }
    }

    private func step(_ offset: Int) {
        if let next = channels.neighbor(of: channel, step: offset) { play(next) }
    }

    /// Az önce hiçbir hesabında yayın bulunmayan kanallar atlanır.
    private func stepToOnAir() {
        var next = channels.neighbor(of: channel, step: 1)
        for _ in 0..<20 {
            guard let candidate = next, model.variants(of: candidate).allSatisfy({ OffAirScreen.isKnown($0.id) }) else { break }
            next = channels.neighbor(of: candidate, step: 1)
        }
        guard let next else { return }
        let count = skips
        play(next)
        skips = count + 1
    }

    private var canSkip: Bool { channels.count > 1 && skips < Self.maximumSkips && !TVOutput.shared.isOn }

    @ViewBuilder
    private var nextChannelButton: some View {
        if channels.count > 1 {
            HStack(spacing: 12) {
                Button(tr("Burada kal")) {
                    skips = Self.maximumSkips
                    isOffAir = false
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .glass(in: .capsule, isInteractive: true)
                Button(tr("Sonraki kanal"), systemImage: "forward.end.fill") {
                    skips = 0
                    stepToOnAir()
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .glass(in: .capsule, isInteractive: true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
        }
    }

    private func revealControls() {
        interactions += 1
        withAnimation(.easeOut(duration: 0.15)) { showsControls = true }
    }

    // MARK: - Görüntü

    private var video: some View {
        ZStack {
            Color.black
            PictureFrame { playback.player.currentItem?.presentationSize ?? .zero } content: {
                VideoLayer(player: playback.player, pictureInPicture: pictureInPicture)
                    .overlay { if enhancement.isOn, playback.embedded == nil { EnhancedVideo(player: playback.player, plan: enhancement) } }
            }
            if let embedded = playback.embedded {
                PictureFrame { embedded.videoSize } content: { EmbeddedSurface(playback: embedded, plan: enhancement) }
                    .overlay { if isCovered { Color.black } }
                    .overlay(alignment: .top) { TVOutputNotice().padding(.top, 60) }
            } else {
                TVOutputNotice().padding(.top, 60).frame(maxHeight: .infinity, alignment: .top)
            }
            if let held {
                PictureFrame { held.videoSize } content: { HeldPictureView(picture: held) }
                    .id(held.id)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            Group { status }.transition(.opacity).animation(.easeInOut(duration: 0.25), value: playback.phase == .opening)
            if playback.phase == .paused, !showsControls { PauseInfo(about: paused).transition(.opacity) }
            if showsControls {
                controls
            } else {
                PlacedClockWeather(usual: .topTrailing, sideSpace: isUpright ? 12 : 60)
                    .padding(.vertical, isFullscreen && isUpright ? 56 : 0)
                ConnectionBadge(sourceID: stream.sourceID, model: model, sideSpace: isUpright ? 12 : 60)
                    .padding(.vertical, isFullscreen && isUpright ? 56 : 0)
            }
        }
        .overlay(alignment: .bottom) { if !isFullscreen, !showsControls { designedFoot } }
        .overlay {
            if isOffAir {
                VStack(spacing: 8) {
                    Text(canSkip ? tr("Yayın yok, sonraki kanala geçiliyor") : tr("Hiçbir hesapta yayın yok")).font(.subheadline).foregroundStyle(.white).shadow(radius: 4)
                    nextChannelButton
                }
            }
        }
        .contentShape(.rect)
        .changesRatioByTouch()
        .onTapGesture {
            if showsChannelPanel {
                withAnimation { showsChannelPanel = false }
            } else if showsControls {
                withAnimation { showsControls = false }
            } else {
                revealControls()
            }
        }
        .playerLevels(sideSpace: isUpright ? 14 : 60, isOn: !showsChannelPanel) { move in
            step(move < 0 ? 1 : -1)
        }
        .overlay(alignment: .trailing) {
            if isFullscreen, showsChannelPanel {
                ChannelList(channels: channels, current: channel, select: play)
                    .scrollContentBackground(.hidden)
                    .clipShape(.rect(cornerRadius: 28))
                    .glass(in: .rect(cornerRadius: 28))
                    .frame(width: 320)
                    .padding(.vertical, isUpright ? 60 : 10)
                    .transition(.move(edge: .trailing))
            }
        }
        .environment(\.colorScheme, .dark)
        .clipped()
    }

    @ViewBuilder
    private var status: some View {
        if isMissing {
            message(tr("Kanal bulunamadı. Listeden kaldırılmış olabilir."))
        } else if ConnectionState.shared.isOffline, playback.phase != .playing, playback.phase != .paused {
            message(tr("İnternet yok"))
        } else {
            switch playback.phase {
            // Dikeyde orta bilgi çubuğunundur, dönen simge üst köşeye geçer.
            case .opening where showsControls && !isFullscreen:
                EmptyView()
            case .opening:
                VStack(spacing: 10) {
                    Artwork(item: channel)
                        .frame(width: 56, height: 56)
                        .clipShape(.rect(cornerRadius: 10))
                    ProgressView().tint(.white)
                }
                .allowsHitTesting(false)
            case .failed(let reason):
                if !isOffAir { message(reason) }
            case .playing, .paused:
                EmptyView()
            }
        }
    }

    /// Sahne'de görüntü alttaki siyaha karışır, Mozaik'te programın adı görüntünün üstünde yazar.
    @ViewBuilder
    private var designedFoot: some View {
        if design == .stage {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 64).allowsHitTesting(false)
        } else if design == .mosaic {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(programme?.title ?? channel.shownName).font(.headline)
                    if let programme { Text(tr("\(channel.shownName), \(programme.minutesLeft) dk kaldı")).font(.caption) }
                }
                .lineLimit(1)
                .shadow(color: .black, radius: 4)
                Spacer()
                FullScreenButton()
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.black)
                    .buttonStyle(.plain)
                    .background(.white, in: .rect(cornerRadius: 12))
            }
            .foregroundStyle(.white)
            .padding(12)
            .background { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
    }

    /// Hata yazısı ortada durur, bilgi çubuğu üstüne binmez.
    private var showsInfo: Bool {
        if case .failed = playback.phase { return isFullscreen }
        return isFullscreen || !isMissing
    }

    private var facts: StreamFacts {
        playback.embedded?.facts ?? StreamFormat.facts(of: playback.player.currentItem)
    }

    private var enhancementLimits: EnhancementLimits {
        let embedded = playback.embedded
        return EnhancementLimits(
            embedded: embedded, facts: facts, badges: embedded?.badges ?? StreamFormat.badges(of: playback.player.currentItem))
    }

    /// Açık ve gerçekten uygulanıyorsa neyi değiştirdiği.
    private var enhancementLabel: String? {
        guard enhancement.isOn, playback.embedded != nil || !playback.player.isExternalPlaybackActive else { return nil }
        let limits = enhancementLimits
        let looks = [
            enhancement.color != .off && limits.color == nil ? tr("Renk") : nil,
            enhancement.sharpens && limits.sharpness == nil ? tr("Netlik") : nil,
        ].compactMap { $0 }.joined(separator: " & ")
        let boost = BoostStatus.shared
        let parts = [
            looks.isEmpty ? nil : looks, boost.height.map { "\($0)p" },
            boost.isSmooth ? (boost.rate ?? facts.knownRate).map { tr("\($0) → \($0 * 2) FPS") } : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Ara kare eklenirken hız iyileştirme etiketinde yazar, ikinci kez yazılmaz.
    private var shownFacts: StreamFacts {
        var shown = facts
        if enhancement.isOn, BoostStatus.shared.isSmooth { shown.frameRate = 0 }
        return shown
    }

    private var info: some View {
        ChannelInfo(
            channel: channel, number: channels.count > 1 ? channels.firstIndex { $0.id == channel.id }.map { $0 + 1 } : nil,
            source: model.sourceName(of: stream), details: [categoryName].compactMap { $0 }, programmes: programmes,
            facts: { shownFacts }, enhancement: enhancementLabel,
            isCompact: !isFullscreen, pick: pick)
    }

    private var controls: some View {
        VStack(spacing: isFullscreen ? nil : 4) {
            HStack {
                if playback.phase == .opening, !isFullscreen { ProgressView().tint(.white) }
                Spacer()
                ClockWeatherBadge { pick(.weather) }
                HStack(spacing: isFullscreen ? 8 : 0) {
                    EnhanceButton(isOpen: $isEnhancing, showsName: isFullscreen, pressed: revealControls) { enhancementLimits }
                    soundButton
                    RatioButton(pressed: revealControls).buttonStyle(WideTapStyle())
                    if isFullscreen || isRoot {
                        sourcePicker.buttonStyle(WideTapStyle())
                        FavoriteButton(item: channel)
                            .font(.title3)
                            .buttonStyle(WideTapStyle())
                    }
                }
                .labelStyle(.iconOnly)
                // Dokunma alanı simgeden geniştir, simge kenardan uzaklaşmasın.
                .padding(.trailing, -8)
            }
            Spacer()
            if isFullscreen, isUpright {
                HStack(spacing: 28) { channelControls }
                    .padding(.horizontal, 20)
                    .glass(in: .capsule, isInteractive: true)
            }
            if showsInfo { info.frame(maxWidth: .infinity, alignment: .leading) }
            HStack {
                // "Otomatik" seçiliyken yayını hangisinin açtığı buradan anlaşılır.
                if playback.phase == .playing || playback.phase == .paused {
                    Label(PlayerEngine.inUse(playback.embedded).shortName, systemImage: "play.square.stack")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel(tr("Oynatıcı: \(PlayerEngine.inUse(playback.embedded).shortName)"))
                        .frame(minHeight: 44)
                        .opens(.engine, pick)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    if !(isFullscreen && isUpright) { channelControls }
                    control(tr("Televizyona gönder"), "tv.badge.wifi") { choosesTV = true }
                    if pictureInPicture.isSupported, playback.embedded == nil {
                        control(tr("Küçük pencere"), "pip.enter") { pictureInPicture.toggle() }
                    }
                    if let embedded = playback.embedded, embedded.offersFloating {
                        control(tr("Küçük pencere"), "pip.enter") { playback.toggleFloating() }
                    }
                    if isFullscreen {
                        control(tr("Kanallar"), "list.bullet") {
                            revealControls()
                            withAnimation { showsChannelPanel = true }
                        }
                    }
                    control(
                        isFullscreen ? tr("Tam ekrandan çık") : tr("Tam ekran"),
                        isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    ) {
                        showsChannelPanel = false
                        revealControls()
                        let isLeaving = isFullscreen
                        if screen.isLandscape { Self.rotate(to: .portrait) }
                        // Basıldığı an geçer, boyu yavaş yavaş büyümez.
                        var instantly = Transaction()
                        instantly.disablesAnimations = true
                        withTransaction(instantly) { screen.fillsPortrait = !isLeaving }
                    }
                    if isUpright {
                        control(tr("Yan çevir"), "rotate.right") {
                            screen.fillsPortrait = false
                            Self.rotate(to: .landscape)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .glass(in: .capsule, isInteractive: true)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, !isFullscreen ? 8 : isUpright ? 56 : 12)
        .padding(.horizontal, isUpright ? 14 : 60)
        .background {
            LinearGradient(
                // Dikeyde bilgi çubuğu görüntünün yarısını tutar, yazılar okunsun diye zemini daha koyudur.
                colors: isFullscreen
                    ? [.black.opacity(0.7), .clear, .clear, .black.opacity(0.7)] : [.black.opacity(0.6), .black.opacity(0.45), .black.opacity(0.8)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .transition(.opacity)
    }

    /// Durdur, tam ekranda yanında önceki ve sonraki kanal. Liste altındayken kanal oradan seçilir.
    @ViewBuilder
    private var channelControls: some View {
        if isFullscreen, channels.count > 1 { control(tr("Önceki kanal"), "backward.end.fill") { step(-1) } }
        control(
            playback.phase == .playing ? tr("Duraklat") : tr("Oynat"),
            playback.phase == .playing ? "pause.fill" : "play.fill"
        ) {
            revealControls()
            playback.togglePause()
        }
        if isFullscreen, channels.count > 1 { control(tr("Sonraki kanal"), "forward.end.fill") { step(1) } }
    }

    /// Yalnızca yayının sesini kapatır, telefonun sesi değişmez. Kanal değişince de kapalı kalır.
    private var soundButton: some View {
        Button(
            playback.isMuted ? tr("Sesi aç") : tr("Sesi kapat"),
            systemImage: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        ) {
            revealControls()
            playback.isMuted.toggle()
        }
        .buttonStyle(WideTapStyle())
        .sensoryFeedback(.impact, trigger: playback.isMuted)
    }

    private func control(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .buttonStyle(WideTapStyle(width: 40))
    }

    static func rotate(to orientations: UIInterfaceOrientationMask) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientations))
    }
}

/// Yayını olmayan kanaldan birkaç saniye sonra sıradakine geçer.
private struct OffAirSkip: ViewModifier {
    let channel: String
    let isOffAir: Bool
    let isPlaying: Bool
    let canSkip: Bool
    let skip: () -> Void
    /// Yayını olan kanala varıldı.
    let found: () -> Void

    func body(content: Content) -> some View {
        content
            .task(id: "\(channel) \(isOffAir)") {
                guard isOffAir, canSkip else { return }
                // Yazının okunmasıyla birlikte kanal açıldıktan yaklaşık 5 saniye sonra geçilir.
                try? await Task.sleep(for: .seconds(4.5))
                if !Task.isCancelled { skip() }
            }
            .task(id: "\(channel) \(isPlaying && !isOffAir)") {
                guard isPlaying, !isOffAir else { return }
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { found() }
            }
    }
}

/// Görüntünün yeri: tam ekranda verilen alanın tamamı, değilse enine göre 16:9.
/// `aspectRatio(nil)` alanı doldurmaz, içindekilerin kendi oranına küçültür.
private struct VideoBox: Layout {
    let fillsSpace: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let space = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 180))
        return fillsSpace ? space : CGSize(width: space.width, height: space.width * 9 / 16)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// Dokununca hemen geçilen kanal listesi. Açık kanal görünür tutulur.
private struct ChannelList: View {
    let channels: [MediaItem]
    let current: MediaItem
    let select: (MediaItem) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            List(channels) { channel in
                let isCurrent = channel.id == current.id
                Button { select(channel) } label: {
                    HStack(spacing: 12) {
                        Artwork(item: channel)
                            .frame(width: 40, height: 40)
                            .clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(channel.shownName)
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .lineLimit(2)
                            SourceLabel(item: channel)
                        }
                        Spacer(minLength: 0)
                        if isCurrent {
                            Image(systemName: "play.circle.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(tr("Açık kanal"))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(CardRowStyle())
                .channelCard(isSelected: isCurrent)
            }
            .cardList()
            .onAppear { proxy.scrollTo(current.id, anchor: .center) }
            .onChange(of: current.id) { _, id in
                withAnimation { proxy.scrollTo(id) }
            }
        }
    }
}

private struct VideoLayer: UIViewRepresentable {
    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    let player: AVPlayer
    let pictureInPicture: PictureInPicture

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        pictureInPicture.screen = view
        pictureInPicture.attach(to: view.playerLayer)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}
}
