import StreamCore
import SwiftUI

/// Dünyanın radyoları türe ve ülkeye göre, hesaplardaki radyolar ve favoriler.
struct RadioView: View {
    private enum Part: String, CaseIterable {
        case countries = "Ülkeler"
        case genres = "Türler"
        case account = "IPTV"
        case favorites = "Favoriler"
    }

    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @State private var part = Part.countries
    @State private var songs = SongMix(.genres)
    @State private var countrySongs = SongMix(.countries)
    @State private var accountSongs = SongMix(.account)
    @State private var favoriteSongs = SongMix(.favorites)
    /// Üstüne başka sayfa açılmadı.
    @State private var isShown = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabVisible) private var isTabVisible
    @AppStorage(SongMix.enabledKey) private var showsSongs = true

    /// Hesaplardaki radyo kategorileri.
    private var accounts: [Catalog.Section] {
        model.catalog(of: .live)?.liveSections.first { $0.group == .radio }?.sections ?? []
    }

    /// Eklenti ve Stalker radyolarının adresi önceden bilinmez, kartlara girmezler.
    private var accountStations: [RadioStation] {
        var seen = Set<String>()
        return accounts.flatMap { section in
            section.items.filter { seen.insert($0.id).inserted }.compactMap { item in
                guard item.addonID == nil, let url = model.liveURL(for: item) else { return nil }
                return RadioStation(item, url: url, category: section.category.name)
            }
        }
    }

    private var favoritesTurn: [String] {
        part == .favorites && showsSongs ? ["\(favoriteSongs.round)"] + radio.favorites.map(\.id) : []
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Bölüm"), selection: $part) {
                ForEach(Part.allCases, id: \.self) { Text($0.shownValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            switch part {
            case .genres:
                List {
                    SongSection(mix: songs)
                    Section(tr("Dünya radyoları")) {
                        ForEach(RadioGenre.general) { genre in NavigationLink(genre.title, value: genre) }
                    }
                    Section(tr("Ülke müzikleri")) {
                        ForEach(RadioGenre.ofCountries) { genre in NavigationLink(genre.title, value: genre) }
                    }
                }
                .listStyle(.insetGrouped)
            case .countries: RadioCountries(songs: countrySongs)
            case .account:
                List {
                    if !accounts.isEmpty {
                        SongSection(mix: accountSongs, categories: accounts.map(\.category.name))
                        Section {
                            ForEach(accounts) { section in
                                NavigationLink(value: AccountRadio(id: section.id)) {
                                    CountRow(title: section.category.name, count: section.items.count)
                                }
                            }
                        }
                    } else if model.isLoading(.live) {
                        ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                    } else {
                        ContentUnavailableView(
                            tr("IPTV radyosu yok"), systemImage: "radio", description: Text(tr("Hesaplarında radyo kategorisi bulunamadı.")))
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.insetGrouped)
            case .favorites:
                List {
                    if radio.favorites.isEmpty {
                        ContentUnavailableView(
                            tr("Favori radyon yok"), systemImage: "star", description: Text(tr("Radyonun yanındaki yıldıza dokun.")))
                            .listRowBackground(Color.clear)
                    } else {
                        SongSection(mix: favoriteSongs)
                        Section { StationRows(stations: radio.favorites) }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .weatherOnTop()
        .navigationTitle(tr("Radyo"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            SleepMenu(isIcon: true)
            // Kartların geçişini altlarındaki düğme durdurur. Kartsız listede gezinti buradan durur.
            if radio.isScanning, !radio.isLockTour {
                Button(tr("Geçişi durdur")) { radio.stay() }.accessibilityHint(tr("Çalan radyoda kalır"))
            }
        }
        .safeAreaInset(edge: .bottom) { RadioBar() }
        .onAppear {
            isShown = true
            radio.releaseIfIdle()
        }
        .onDisappear { isShown = false }
        .onChange(of: isTabVisible) { if isTabVisible { radio.releaseIfIdle() } else { radio.leaveTour() } }
        // Seçilen radyo açılmazsa kartlar sessiz kalmaz, gezmeyi sürdürür.
        .onChange(of: radio.phase) { if radio.phase == .failed, isShown, isTabVisible { radio.releaseIfIdle() } }
        .onChange(of: scenePhase) { if scenePhase == .background, !LockSection.radio.isOn { radio.leaveTour() } }
        .task { await model.loadIfNeeded(.live) }
        .task(id: favoritesTurn) { if !favoritesTurn.isEmpty { await favoriteSongs.load(own: radio.favorites) } }
        .task(id: "\(showsSongs && part == .account)-\(accountSongs.round)-\(model.isLoading(.live))") {
            if showsSongs, part == .account { await accountSongs.load(own: accountStations) }
        }
        .onChange(of: part) {
            radio.releaseIfIdle()
        }
        // Bölüm açılmadan yüklenir, açınca kartlar hazırdır.
        .task(id: "\(showsSongs)-\(countrySongs.round)") { if showsSongs { await countrySongs.load() } }
        .task(id: "\(showsSongs)-\(songs.round)") { if showsSongs { await songs.load() } }
    }
}

extension View {
    /// Radyo listeleri `mediaDestinations` ile yığının kökünde tanımlanır. Sonradan açılan ekranda
    /// tanımlanınca iOS dokunulan satırı açmayabiliyor.
    func radioDestinations() -> some View {
        navigationDestination(for: AccountRadio.self) { AccountRadioView(category: $0) }
        .navigationDestination(for: RadioCountry.self) { country in
            CountryStations(country: country.code)
                .navigationTitle(country.name)
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) { RadioBar() }
        }
        .navigationDestination(for: RadioGenre.self) { genre in
            WorldGenreStations(genre: genre)
                .navigationTitle(genre.title)
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) { RadioBar() }
        }
    }
}

extension RadioCountry {
    var name: String { Self.name(of: code) }

    private static var turkish: Locale { AppLanguage.locale }

    static func name(of code: String) -> String { turkish.localizedString(forRegionCode: code) ?? code }
}

/// Listelerin başındaki, o an çalan şarkıların kartları.
private struct SongSection: View {
    @AppStorage(SongMix.enabledKey) private var isShown = true
    let mix: SongMix
    var categories: [String] = []

    var body: some View {
        if isShown, !mix.cards.isEmpty {
            Section {
                SongCarousel(mix: mix)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        } else if isShown, mix.isChanging {
            Section { ProgressView().frame(maxWidth: .infinity, minHeight: 120).listRowBackground(Color.clear) }
        }
        // Seçilen listeden kart gelmese de seçim değiştirilebilsin.
        if isShown { Section { RadioCardChoiceRow(mix: mix, categories: categories) } }
    }
}

private struct RadioCountries: View {
    let songs: SongMix
    @State private var countries: [RadioCountry]?
    @State private var failure: String?
    @State private var query = ""

    private var shown: [RadioCountry] {
        // Türkiye en üstte, kalanı radyo sayısına göre.
        let all = (countries ?? []).filter { $0.code == "TR" } + (countries ?? []).filter { $0.code != "TR" }
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        List {
            if query.isEmpty { SongSection(mix: songs) }
            Section {
                ForEach(shown) { country in
                    NavigationLink(value: country) {
                        LabeledContent(country.name, value: country.stationCount.formatted())
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .topSearch(text: $query, prompt: tr("Ülke ara"))
        .overlay { RadioLoading(isLoading: countries == nil, failure: failure) { failure = nil } }
        .task(id: failure == nil) {
            guard countries == nil, failure == nil else { return }
            do {
                countries = try await RadioDirectory(http: URLSessionFetcher()).countries()
            } catch {
                if !Task.isCancelled { failure = error.userMessage }
            }
        }
    }
}

private struct CountryStations: View {
    let country: String
    @State private var stations: [RadioStation]?
    @State private var byGenre: [RadioGenre: [RadioStation]] = [:]
    @State private var genre: RadioGenre?
    @State private var failure: String?
    @State private var query = ""

    private var shown: [RadioStation] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let all = genre.map { byGenre[$0] ?? [] } ?? stations ?? []
        return words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        StationList(stations: shown)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !byGenre.isEmpty { GenreBar(genres: RadioGenre.allCases.filter { byGenre[$0] != nil }, chosen: $genre) }
            }
            .topSearch(text: $query, prompt: tr("Radyo ara"))
            .overlay { RadioLoading(isLoading: stations == nil, failure: failure) { failure = nil } }
            .task(id: failure == nil) {
                guard stations == nil, failure == nil else { return }
                do {
                    let all = try await RadioDirectory(http: URLSessionFetcher()).stations(in: country)
                    byGenre = await Self.grouped(all)
                    stations = all
                } catch {
                    if !Task.isCancelled { failure = error.userMessage }
                }
            }
    }

    /// En az üç radyosu olan türler.
    private nonisolated static func grouped(_ stations: [RadioStation]) async -> [RadioGenre: [RadioStation]] {
        var groups: [RadioGenre: [RadioStation]] = [:]
        for station in stations {
            for genre in station.genres { groups[genre, default: []].append(station) }
        }
        return groups.filter { $0.value.count >= 3 }
    }
}

/// Tek türün radyoları, bütün ülkeler aynı listede.
private struct WorldGenreStations: View {
    let genre: RadioGenre
    @State private var stations: [RadioStation]?
    @State private var failure: String?
    @State private var query = ""

    private var shown: [RadioStation] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let all = stations ?? []
        return words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        StationList(stations: shown, showsCountry: true)
            .topSearch(text: $query, prompt: tr("Radyo ara"))
            .overlay {
                if stations?.isEmpty == true {
                    ContentUnavailableView(tr("Bu türde radyo bulunamadı"), systemImage: "radio")
                } else {
                    RadioLoading(isLoading: stations == nil, failure: failure) { failure = nil }
                }
            }
            .task(id: failure == nil) {
                guard stations == nil, failure == nil else { return }
                do {
                    stations = try await RadioDirectory(http: URLSessionFetcher()).stations(of: genre)
                } catch {
                    if !Task.isCancelled { failure = error.userMessage }
                }
            }
    }
}

/// Radyo türleri, yana kayan düğmeler.
private struct GenreBar: View {
    let genres: [RadioGenre]
    @Binding var chosen: RadioGenre?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(tr("Tümü"), genre: nil)
                ForEach(genres) { chip($0.title, genre: $0) }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .background(.background)
    }

    private func chip(_ title: String, genre: RadioGenre?) -> some View {
        let isChosen = chosen == genre
        return Button(title) { chosen = genre }
            .font(.subheadline.weight(isChosen ? .semibold : .regular))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(isChosen ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(isChosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.fill.tertiary), in: .capsule)
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct RadioLoading: View {
    let isLoading: Bool
    let failure: String?
    let retry: () -> Void

    var body: some View {
        if let failure {
            VStack(spacing: 12) {
                Text(failure).multilineTextAlignment(.center)
                Button(tr("Yeniden dene"), action: retry).mainButton()
            }
            .padding()
        } else if isLoading {
            ProgressView()
        }
    }
}

private struct StationList: View {
    let stations: [RadioStation]
    var showsCountry = false

    var body: some View {
        List { StationRows(stations: stations, showsCountry: showsCountry) }.listStyle(.insetGrouped)
    }
}

private struct StationRows: View {
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(SongMix.enabledKey) private var showsSongs = true
    let stations: [RadioStation]
    var showsCountry = false

    var body: some View {
        ForEach(stations) { station in
            HStack(spacing: 12) {
                Button { radio.play(station, in: stations) } label: {
                    HStack(spacing: 12) {
                        StationLogo(station: station)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(station.name).lineLimit(2)
                            if let song = song(of: station) {
                                Text(song.line).font(.caption).foregroundStyle(.tint).lineLimit(1)
                            }
                            if showsCountry, !station.country.isEmpty {
                                Text(RadioCountry.name(of: station.country)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if radio.station?.id == station.id {
                            Image(systemName: "waveform").foregroundStyle(.tint).accessibilityLabel(tr("Çalıyor"))
                        }
                    }
                    .contentShape(.rect)
                }
                let isFavorite = radio.isFavorite(station)
                Button(
                    isFavorite ? tr("Favorilerden çıkar") : tr("Favorilere ekle"), systemImage: isFavorite ? "star.fill" : "star"
                ) { radio.toggleFavorite(station) }
                .labelStyle(.iconOnly)
                .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .task(id: showsSongs) { if showsSongs { await StationSongs.shared.follow(station) } }
        }
    }

    private func song(of station: RadioStation) -> RadioSong? {
        if radio.station?.id == station.id, let song = radio.song { return song }
        return showsSongs ? StationSongs.shared.entries[station.id]?.song : nil
    }
}

/// Radyonun logosu, yoksa çalan şarkının resmi, o da yoksa adının baş harfleri.
struct StationLogo: View {
    let station: RadioStation
    /// Verilirse logonun yerine geçer.
    var picture: URL?

    var body: some View {
        AsyncImage(url: picture ?? station.logo ?? StationSongs.shared.entries[station.id]?.picture) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Text(initials).font(.headline).foregroundStyle(.secondary)
        }
        .frame(width: 44, height: 44)
        .background(.fill.tertiary)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private var initials: String {
        let words = station.name.split { !$0.isLetter && !$0.isNumber }
        // "Radyo Seymen" için "RS" yerine "S" daha ayırt edicidir.
        let own = words.filter { !["radyo", "radio", "fm"].contains($0.lowercased()) }
        return (own.isEmpty ? words : own).prefix(2).compactMap(\.first).map(String.init).joined()
            .uppercased(with: Locale(identifier: "tr_TR"))
    }
}

/// Çalan radyo ve durdurma düğmesi. Radyo açık değilse yer kaplamaz.
struct RadioBar: View {
    @Environment(RadioPlayer.self) private var radio

    var body: some View {
        if let station = radio.station {
            HStack(spacing: 12) {
                StationLogo(station: station, picture: radio.picture)
                VStack(alignment: .leading) {
                    Text(station.name).font(.headline).lineLimit(1)
                    Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if radio.phase == .opening { ProgressView() }
                let isOn = radio.isOn
                HStack(spacing: 2) {
                    button(tr("Önceki radyo"), symbol: "backward.fill") { Task { await radio.skip(-1, tour: nil, station: nil) } }
                    button(isOn ? tr("Duraklat") : tr("Çal"), symbol: isOn ? "pause.fill" : "play.fill") { radio.toggle() }
                        .font(.title2)
                    button(tr("Sonraki radyo"), symbol: "forward.fill") { Task { await radio.skip(1, tour: nil, station: nil) } }
                    button(tr("Radyoyu kapat"), symbol: "xmark") { radio.close() }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 10)
            // Düğmenin yanına denk gelen dokunuş arkadaki listede başka radyo açmaz.
            .background { Color.clear.contentShape(.rect).onTapGesture {} }
            .glass(in: .rect(cornerRadius: 26))
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    /// Parmağın rahat bulacağı büyüklükte düğme.
    private func button(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 44, height: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityLabel(title)
    }

    private var status: String {
        switch radio.phase {
        case .stopped: tr("Durdu")
        case .opening: tr("Açılıyor")
        case .playing: radio.song.map { [$0.artist, $0.title].filter { !$0.isEmpty }.joined(separator: " - ") } ?? tr("Canlı")
        case .failed: tr("Bu radyo şu an açılmıyor")
        }
    }
}

extension View {
    /// Video açılınca radyo susar.
    func stopsRadio(keepsWeatherRow: Bool = false, hidesTabBar: Bool = true) -> some View {
        modifier(RadioStop(keepsWeatherRow: keepsWeatherRow, hidesTabBar: hidesTabBar))
    }
}

private struct RadioStop: ViewModifier {
    @Environment(RadioPlayer.self) private var radio
    let keepsWeatherRow: Bool
    let hidesTabBar: Bool
    @State private var isShown = false
    @State private var isCounted = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                radio.stop()
                FloatingTour.shared.stop()
                isShown = true
                count(hidesTabBar)
            }
            .onChange(of: hidesTabBar) { if isShown { count(hidesTabBar) } }
            .onDisappear {
                isShown = false
                count(false)
            }
    }

    private func count(_ isOpen: Bool) {
        guard isOpen != isCounted else { return }
        isCounted = isOpen
        let presence = PlayerPresence.shared
        let step = isOpen ? 1 : -1
        presence.openPlayers = max(0, presence.openPlayers + step)
        if keepsWeatherRow { presence.pagesWithRow = max(0, presence.pagesWithRow + step) }
    }
}
