import StreamCore
import SwiftUI

/// Gömülü oynatıcının görüntüsü. Kareleri okunabilen oynatıcıda Olc Enhance üstüne çizilir.
struct EmbeddedSurface: View {
    let playback: any EmbeddedPlayback
    var plan = EnhancementPlan()

    var body: some View {
        PlainSurface(playback: playback, plan: plan)
            .overlay {
                if plan.isOn, playback.sharesFrames {
                    EnhancedVideo(player: nil, embedded: playback, plan: plan)
                }
            }
    }
}

private struct PlainSurface: UIViewRepresentable {
    let playback: any EmbeddedPlayback
    let plan: EnhancementPlan

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.isUserInteractionEnabled = false
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        playback.enhance(plan)
        let video = playback.view
        guard video.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        video.frame = container.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(video)
    }
}

/// Film ve bölümler için gömülü oynatıcı ekranı: durdurma, sarma, ses ve altyazı seçimi.
struct EmbeddedScreen: View {
    @Environment(AppModel.self) private var model
    let playback: any EmbeddedPlayback
    let about: PlayingTitle
    let toggleFloating: () -> Void
    @AppStorage(LiveSettings.controlSeconds) private var controlSeconds = LiveSettings.defaultControlSeconds
    @AppStorage(LiveSettings.skip) private var skip = LiveSettings.defaultSkip
    @Enhancement private var enhancement
    @State private var isEnhancing = false
    @AppStorage(LiveSettings.buttonPlace) private var buttonPlace = PlayerButtonPlace.screen
    @State private var screen = ScreenShape.shared
    @State private var showsControls = true
    @State private var scrubbing: Double?
    @State private var choosing: TrackKind?

    private enum TrackKind: String, Identifiable {
        case audio = "Ses"
        case subtitles = "Altyazı"
        var id: Self { self }
    }

    @State private var interactions = 0

    var body: some View {
        ZStack {
            PictureFrame { playback.videoSize } content: { EmbeddedSurface(playback: playback, plan: enhancement) }
                .ignoresSafeArea(edges: screen.isLandscape ? .all : [])
            if playback.phase == .opening { ProgressView().tint(.white) }
            if playback.phase == .paused, !showsControls { PauseInfo(about: about).transition(.opacity) }
            if showsControls { controls.transition(.opacity) }
        }
        .overlay { PlacedClockWeather(usual: .top, isUsualOnly: showsControls) }
        .overlay { if !showsControls { ConnectionBadge(sourceID: about.item?.sourceID, model: model) } }
        .playerBar(showsBar: showsControls)
        .sheet(item: $choosing) { trackPage($0) }
        .contentShape(.rect)
        .changesRatioByTouch()
        .onTapGesture {
            interactions += 1
            withAnimation { showsControls.toggle() }
        }
        // Alttaki ilerleme çubuğunu sürüklemek sesi değiştirmesin.
        .playerLevels(bottomSpace: showsControls ? 70 : 20)
        #if DEBUG
        .task {
            // Derleme işi küçük pencereyi dokunmadan dener.
            guard UserDefaults.standard.bool(forKey: "kucukPencere") else { return }
            while playback.phase != .playing, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, !(playback is KSPlayback && playback.isFloating) { toggleFloating() }
        }
        #endif
        .task(id: interactions) {
            try? await Task.sleep(for: .seconds(controlSeconds))
            guard !Task.isCancelled, scrubbing == nil, !isEnhancing, !SpokenControls.stay else { return }
            withAnimation { showsControls = false }
        }
        .onChange(of: isEnhancing) { interactions += 1 }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: 20) {
                Spacer()
                EnhanceButton(isOpen: $isEnhancing, showsName: true, pressed: { interactions += 1 }) {
                    EnhancementLimits(embedded: playback, facts: playback.facts, badges: playback.badges)
                }
                RatioButton { interactions += 1 }
                if playback.offersFloating { button(tr("Küçük pencere"), "pip.enter", action: toggleFloating) }
                trackMenus
            }
            Spacer()
            if buttonPlace == .screen {
                HStack(spacing: 44) { playButtons }.font(.largeTitle)
                Spacer()
                if playback.length > 0 { timeline }
            } else {
                HStack(spacing: 12) {
                    HStack(spacing: 4) { playButtons }.font(.title3)
                    if playback.length > 0 { timeline } else { Spacer() }
                }
            }
        }
        .foregroundStyle(.white)
        .padding()
        .background(.black.opacity(0.45))
    }

    @ViewBuilder
    private var playButtons: some View {
        button(tr("\(skip) saniye geri"), "gobackward.\(skip)") { playback.seek(to: playback.time - Double(skip)) }
        if playback.phase == .playing {
            button(tr("Duraklat"), "pause.fill") { playback.pause() }
        } else {
            button(tr("Oynat"), "play.fill") { playback.play() }
        }
        button(tr("\(skip) saniye ileri"), "goforward.\(skip)") { playback.seek(to: playback.time + Double(skip)) }
    }

    private var timeline: some View {
        HStack(spacing: 12) {
            Text(Self.text(scrubbing ?? playback.time))
            Slider(
                value: Binding(get: { scrubbing ?? min(playback.time, playback.length) }, set: { scrubbing = $0 }),
                in: 0...playback.length
            ) { isEditing in
                interactions += 1
                guard !isEditing, let target = scrubbing else { return }
                playback.seek(to: target)
                scrubbing = nil
            }
            .accessibilityLabel(tr("Konum"))
            Text(Self.text(playback.length))
        }
        .font(.caption.monospacedDigit())
    }

    @ViewBuilder
    private var trackMenus: some View {
        let audio = playback.audioTracks
        if audio.count > 1 {
            button(tr("Ses"), "waveform") { choosing = .audio }
        }
        if !playback.subtitles.isEmpty {
            button(tr("Altyazı"), "captions.bubble") { choosing = .subtitles }
        }
    }

    /// Ayrı sayfadır, görüntünün üstündeki düğmeler gizlenince kapanmaz.
    private func trackPage(_ kind: TrackKind) -> some View {
        NavigationStack {
            List {
                switch kind {
                case .audio:
                    ForEach(playback.audioTracks) { track in
                        trackRow(track.name, isSelected: track.isSelected) {
                            playback.selectAudio(track.id)
                            AudioLanguage.remember(track.name, for: about.item)
                        }
                    }
                case .subtitles:
                    trackRow(tr("Kapalı"), isSelected: !playback.subtitles.contains { $0.isSelected }) {
                        playback.selectSubtitle(nil)
                    }
                    ForEach(playback.subtitles) { track in
                        trackRow(track.name, isSelected: track.isSelected) { playback.selectSubtitle(track.id) }
                    }
                }
            }
            .navigationTitle(kind.shownValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { choosing = nil } }
        }
        .presentationDetents([.medium, .large])
    }

    private func trackRow(_ name: String, isSelected: Bool, select: @escaping () -> Void) -> some View {
        Button {
            select()
            choosing = nil
        } label: {
            HStack {
                Text(name)
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol) {
            interactions += 1
            action()
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
    }

    private static func text(_ seconds: Double) -> String {
        let duration = Duration.seconds(Int(seconds))
        return seconds >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}

/// Oynatıcı seçimi. Boş değer otomatik demektir.
struct EnginePicker: View {
    @AppStorage(PlayerEngine.storageKey) private var chosen = ""

    var body: some View {
        // Eski sürümden veya yedekten kalan, artık olmayan oynatıcı otomatik sayılır.
        Picker(selection: Binding(get: { PlayerEngine(rawValue: chosen)?.rawValue ?? "" }, set: { chosen = $0 })) {
            Text(tr("Otomatik")).tag("")
            ForEach(PlayerEngine.allCases) { Text($0.name).tag($0.rawValue) }
        } label: {
            Label(tr("Oynatıcı motoru"), systemImage: "play.rectangle.on.rectangle")
        }
    }
}
