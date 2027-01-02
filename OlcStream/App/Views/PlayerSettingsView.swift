import StreamCore
import SwiftUI

/// Oynayan içeriğin ekranda gösterilen bilgisi.
struct PlayingTitle {
    let title: String
    /// Dizide "Sezon 1, Bölüm 2".
    var episode: String?
    var info: TitleInfo?
    /// Oynayan bir kameraysa kendisi.
    var camera: TrafficCamera?
    /// Hesaptan geliyorsa kendisi.
    var item: MediaItem?
}

/// Oynatıcının bütün seçimleri tek pencerede.
struct PlayerSettingsView: View {
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    let about: PlayingTitle
    /// Film veya dizi değilse `nil`.
    let subtitles: OnlineSubtitles?
    /// iPhone'un oynatıcısı kullanılıyorsa `nil`.
    let embedded: (any EmbeddedPlayback)?
    let badges: [String]
    let choices: [StreamChoice]
    @Binding var stream: URL?
    @Binding var speed: Float
    /// Yayın başka uygulamada açılırken görüntü durur, açılınca bu ekran kapanır.
    var pause: () -> Void = {}
    var handedOver: () -> Void = {}
    @Environment(AppModel.self) private var model
    @State private var connections: String?
    @AppStorage(PauseInfo.enabledKey) private var showsPauseInfo = true
    @AppStorage(PlayerLevels.enabledKey) private var changesLevels = true
    @Enhancement private var enhancement
    @Environment(\.dismiss) private var dismiss
    /// Oynatıcının parçaları değişince liste yeniden okunur.
    @State private var changes = 0

    var body: some View {
        NavigationStack {
            List {
                if let camera = about.camera {
                    CameraFacts(camera: camera, badges: badges)
                } else {
                    Section {
                        NavigationLink { TitleFactsView(about: about, badges: badges) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Label(tr("İçerik bilgisi"), systemImage: "info.circle")
                                if !badges.isEmpty { FormatBadges(badges: badges) }
                            }
                        }
                    }
                }
                Section {
                    if let subtitles {
                        NavigationLink { SubtitleChoices(subtitles: subtitles, embedded: embedded) } label: {
                            LabeledContent {
                                Text(subtitleState(subtitles, change: changes)).lineLimit(1)
                            } label: {
                                Label(tr("Altyazı"), systemImage: "captions.bubble")
                            }
                        }
                        // Altyazı sayfasından dönünce seçim yeniden okunur.
                        .onAppear { changes += 1 }
                        NavigationLink { SubtitleSettingsView() } label: {
                            Label(tr("Altyazı görünümü"), systemImage: "textformat.size")
                        }
                    }
                    if let embedded, embedded.audioTracks.count > 1 {
                        Picker(selection: audio(embedded)) {
                            ForEach(embedded.audioTracks) { Text($0.name).tag($0.id) }
                        } label: {
                            Label(tr("Ses"), systemImage: "waveform")
                        }
                        .id(changes)
                    }
                }
                Section {
                    Picker(selection: $speed) {
                        ForEach(Self.speeds, id: \.self) { Text(Self.name(of: $0)).tag($0) }
                    } label: {
                        Label(tr("Oynatma hızı"), systemImage: "gauge.with.dots.needle.67percent")
                    }
                    PictureRatioLink(isSystemPlayer: embedded == nil)
                    ControlTimePicker()
                    if choices.count > 1 {
                        Picker(selection: $stream) {
                            ForEach(choices, id: \.self) { Text($0.name).tag(Optional($0.url)) }
                        } label: {
                            Label(tr("Yayın"), systemImage: "list.triangle")
                        }
                    }
                    EnginePicker()
                    if let stream, OutsidePlayer.canOpen(stream) {
                        NavigationLink {
                            OutsidePlayersView(stream: stream, pause: pause, handedOver: handedOver)
                        } label: {
                            Label(tr("Başka oynatıcıda aç"), systemImage: "arrow.up.forward.app")
                        }
                    }
                    if let connections {
                        LabeledContent { Text(connections) } label: { Label(tr("Hesaptaki bağlantı"), systemImage: "person.2") }
                    }
                } footer: {
                    Text(tr("Oynatıcı değişince video kaldığın yerden sürer. HDR için AVPlayer veya KSPlayer, Dolby Atmos için AVPlayer gerekir. \"Otomatik\" uygun olanı kendisi seçer."))
                }
                Section {
                    EnhancementRows(plan: $enhancement, limits: EnhancementLimits(embedded: embedded, facts: embedded?.facts ?? StreamFacts(), badges: badges))
                } header: {
                    Text(PictureEnhancement.name)
                } footer: {
                    Text(tr("Seçimler Canlı TV'de de geçerlidir. Kare hızı ve çözünürlük daha çok pil harcar, telefon ısınınca hafifler."))
                }
                Section {
                    Toggle(PlayerLevels.label, isOn: $changesLevels)
                } footer: {
                    Text(tr("Görüntüde yukarı aşağı kaydırınca parlaklık, sağa sola kaydırınca ses değişir."))
                }
                if about.camera == nil {
                    Section {
                        // Altyazı yalnızca film ve dizide vardır.
                        Toggle(subtitles == nil ? PauseInfo.liveLabel : tr("Durdurunca film bilgisini göster"), isOn: $showsPauseInfo)
                    }
                }
            }
            .pickerStyle(.navigationLink)
            .navigationTitle(tr("Ayarlar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .task { connections = await openConnections() }
    }

    /// Hesapta şu an açık olan ve izin verilen bağlantı. Yalnızca Xtream hesapları bildirir.
    private func openConnections() async -> String? {
        guard let item = about.item, let source = model.sources.first(where: { $0.id == item.sourceID }),
            let status = try? await model.accountReport(of: source).status, let most = status.maxConnections
        else { return nil }
        return "\(status.activeConnections ?? 0) / \(most)"
    }

    /// Videonun kendi altyazısı seçimini haber vermez, `change` satırı yeniden okutur.
    private func subtitleState(_ subtitles: OnlineSubtitles, change _: Int) -> String {
        if let file = subtitles.ownFile { return file }
        if let option = subtitles.selected {
            if subtitles.subtitle == nil { return tr("İndiriliyor") }
            return SubtitleOption.languageName(option.language)
        }
        return embedded?.subtitles.first(where: \.isSelected)?.name ?? tr("Kapalı")
    }

    private func audio(_ embedded: any EmbeddedPlayback) -> Binding<String> {
        Binding(
            get: { embedded.audioTracks.first { $0.isSelected }?.id ?? "" },
            set: {
                let id = $0
                embedded.selectAudio(id)
                if let track = embedded.audioTracks.first(where: { $0.id == id }) { AudioLanguage.remember(track.name, for: about.item) }
                changes += 1
            })
    }

    static func name(of speed: Float) -> String {
        speed == 1 ? tr("Normal (1x)") : "\(speed.formatted())x"
    }
}

/// "4K", "HDR10", "Dolby Atmos" etiketleri.
struct FormatBadges: View {
    let badges: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(badges, id: \.self) { badge in
                Text(badge)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Kameranın nerede olduğu.
private struct CameraFacts: View {
    let camera: TrafficCamera
    let badges: [String]

    var body: some View {
        Section(tr("Kamera bilgisi")) {
            LabeledContent(tr("Kamera"), value: camera.name)
            if let region = camera.region {
                LabeledContent(tr("Ülke"), value: translated(region.country))
                if let area = region.area { LabeledContent(tr("Bölge"), value: translated(area)) }
            }
            if !camera.place.isEmpty { LabeledContent(camera.region == .turkey ? tr("İl") : tr("Yer"), value: camera.place) }
            if !badges.isEmpty { LabeledContent(tr("Kalite")) { FormatBadges(badges: badges) } }
        }
    }
}

private struct TitleFactsView: View {
    let about: PlayingTitle
    let badges: [String]

    var body: some View {
        List {
            Section {
                Text(about.info?.name ?? about.title).font(.title3.bold())
                if let episode = about.episode { Text(episode) }
                if !badges.isEmpty { FormatBadges(badges: badges) }
            }
            if let info = about.info {
                if let plot = info.plot { Section(tr("Özet")) { Text(plot) } }
                Section {
                    fact(tr("IMDb puanı"), info.rating?.formatted(.number.precision(.fractionLength(1))))
                    fact(tr("Yıl"), info.year.map(String.init))
                    fact(tr("Süre"), info.runtime?.replacingOccurrences(of: "min", with: tr("dk")))
                    fact(tr("Tür"), info.genres.map(\.shownValue).joined(separator: ", "))
                    fact(tr("Yönetmen"), info.directors?.joined(separator: ", "))
                }
                if !info.cast.isEmpty { Section(tr("Oyuncular")) { ForEach(info.cast, id: \.self) { Text($0) } } }
            }
        }
        .navigationTitle(tr("İçerik bilgisi"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func fact(_ name: String, _ value: String?) -> some View {
        if let value, !value.isEmpty { LabeledContent(name, value: value) }
    }
}

/// Altyazı kaynağı: videonun içindekiler, OpenSubtitles ve kullanıcının kendi dosyası.
private struct SubtitleChoices: View {
    let subtitles: OnlineSubtitles
    let embedded: (any EmbeddedPlayback)?
    @State private var picksFile = false
    @State private var isUnreadable = false
    @State private var changes = 0
    /// Boşsa seçili altyazının dili, o da yoksa Türkçe.
    @State private var chosenLanguage: String?

    var body: some View {
        List {
            Section {
                row(tr("Kapalı"), isSelected: subtitles.subtitle == nil && !(embedded?.subtitles.contains(where: \.isSelected) ?? false)) {
                    embedded?.selectSubtitle(nil)
                    Task { await subtitles.select(nil) }
                }
                Button(tr("Kendi altyazını yükle"), systemImage: "folder") { picksFile = true }
                if let file = subtitles.ownFile { row(file, isSelected: true) {} }
            } footer: {
                Text(tr("Dosyalar'dan SRT veya VTT seçebilirsin."))
            }
            if subtitles.subtitle != nil {
                Section(tr("Zamanlama")) {
                    @Bindable var subtitles = subtitles
                    Stepper(
                        tr("Kayma: \(subtitles.delay.formatted(.number.precision(.fractionLength(1)))) sn"),
                        value: $subtitles.delay, in: -60...60, step: 0.5)
                }
            }
            if let embedded, !embedded.subtitles.isEmpty {
                Section(tr("Videonun içindekiler")) {
                    ForEach(embedded.subtitles) { track in
                        row(track.name, isSelected: track.isSelected) {
                            Task { await subtitles.select(nil) }
                            embedded.selectSubtitle(track.id)
                        }
                    }
                }
            }
            switch subtitles.state {
            case .idle, .loading: Section("OpenSubtitles") { ProgressView() }
            case .unavailable(let reason): Section("OpenSubtitles") { Text(reason).foregroundStyle(.secondary) }
            case .ready: EmptyView()
            }
            if !subtitles.options.isEmpty { online }
        }
        // Videonun kendi altyazı seçimi haber vermeden değişir.
        .id(changes)
        .navigationTitle(tr("Altyazı"))
        .navigationBarTitleDisplayMode(.inline)
        .picksFile(isPresented: $picksFile) { file in
            if subtitles.load(file) { embedded?.selectSubtitle(nil) } else { isUnreadable = true }
        }
        .alert(tr("Bu dosyada altyazı bulunamadı"), isPresented: $isUnreadable) {}
    }

    private var online: some View {
        // Türkçe ve İngilizce başta gelir, sıra korunur.
        let languages = subtitles.options.map(\.language).uniqued
        let shown = chosenLanguage ?? subtitles.selected?.language ?? languages.first ?? ""
        let options = subtitles.options.filter { $0.language == shown }
        let name = SubtitleOption.languageName(shown)
        return Section("OpenSubtitles") {
            Picker(tr("Dil"), selection: Binding(get: { shown }, set: { chosenLanguage = $0 })) {
                ForEach(languages, id: \.self) { Text(SubtitleOption.languageName($0)).tag($0) }
            }
            .pickerStyle(.menu)
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                row(option.release.isEmpty ? "\(name) \(index + 1)" : option.release, isSelected: option == subtitles.selected) {
                    embedded?.selectSubtitle(nil)
                    Task { await subtitles.select(option) }
                }
            }
        }
    }

    private func row(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            changes += 1
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Video durdurulunca görüntünün üstünde filmin veya kanalın bilgisi.
struct PauseInfo: View {
    static let enabledKey = "durduruncaBilgi"
    static let liveLabel = tr("Durdurunca yayın bilgisini göster")

    let about: PlayingTitle
    @AppStorage(PauseInfo.enabledKey) private var isEnabled = true

    var body: some View {
        if isEnabled, about.camera == nil {
            let info = about.info
            GeometryReader { screen in
                let isSmall = screen.size.height < 300
                HStack(alignment: .bottom, spacing: 16) {
                    if screen.size.width > 500, let poster = info?.posterURL {
                        AsyncImage(url: poster) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                            .frame(maxHeight: screen.size.height * 0.6)
                            .clipShape(.rect(cornerRadius: 12))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        if let episode = about.episode { Text(episode).font(.caption).foregroundStyle(.white.opacity(0.7)) }
                        Text(info?.name ?? about.title).font(isSmall ? .headline : .title2.bold()).lineLimit(2)
                        if let info {
                            HStack(spacing: 10) {
                                RatingLabel(info: info)
                                Text(facts(info)).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                            }
                        }
                        if let plot = info?.plot { Text(plot).font(.footnote).lineLimit(isSmall ? 2 : 4) }
                        if !isSmall, let info {
                            credit(tr("Yönetmen"), info.directors ?? [])
                            credit(tr("Oyuncular"), Array(info.cast.prefix(5)))
                        }
                    }
                    Spacer(minLength: 0)
                    TimelineView(.everyMinute) { Text($0.date, format: .dateTime.hour().minute()).font(.title3.monospacedDigit()) }
                }
                .foregroundStyle(.white)
                .padding(isSmall ? 16 : 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .background(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)
        }
    }

    private func facts(_ info: TitleInfo) -> String {
        let genres = info.genres.prefix(3).map(\.shownValue).joined(separator: ", ")
        return [info.year.map(String.init), info.runtime?.replacingOccurrences(of: "min", with: tr("dk")), genres.isEmpty ? nil : genres]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func credit(_ role: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            Text("\(role): \(names.joined(separator: ", "))").font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
    }
}
