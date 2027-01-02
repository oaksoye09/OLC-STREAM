import AppIntents
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

/// Seçilen radyoyu uygulamayı açmadan çalar ve durdurur.
struct RadioWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "radyo", intent: RadioChoice.self, provider: RadioProvider()) { entry in
            RadioWidgetView(entry: entry).containerBackground(for: .widget) { RadioBackground(entry: entry) }
        }
        .configurationDisplayName(tr("Radyo"))
        .description(tr("Uygulamayı açmadan radyo çalar. Radyoyu, listeyi ve geçişi seçmek için widget'a uzun bas."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

/// Widget'a uzun basınca "Widget'ı Düzenle" ile açılan seçim.
struct RadioChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Radyo"

    @Parameter(title: "Ne çalsın", default: .single)
    var order: RadioOrder

    @Parameter(title: "Radyo")
    var station: StationEntity?

    @Parameter(title: "Hangi radyolar")
    var list: RadioListEntity?

    @Parameter(title: "Geçiş süresi", default: .halfMinute)
    var duration: RadioDuration

    @Parameter(title: "Uyku zamanlayıcısı", default: .off)
    var sleep: RadioSleep

    static var parameterSummary: some ParameterSummary {
        Switch(\RadioChoice.$order) {
            Case(RadioOrder.single) {
                Summary {
                    \.$order
                    \.$station
                    \.$sleep
                }
            }
            Case(RadioOrder.fixed) {
                Summary {
                    \.$order
                    \.$list
                    \.$sleep
                }
            }
            DefaultCase {
                Summary {
                    \.$order
                    \.$list
                    \.$duration
                    \.$sleep
                }
            }
        }
    }

    /// Tek radyo seçiliyse boştur.
    var tour: RadioTour? {
        guard order != .single else { return nil }
        return RadioTour(
            list: list?.id ?? RadioTour.turkey, isShuffled: order == .shuffled, seconds: duration.seconds,
            stays: order == .fixed || duration == .off, sleep: sleep.minutes)
    }
}

enum RadioOrder: String, AppEnum {
    /// `fixed`: listeden çalar, yalnızca ileri ve geri düğmesiyle değişir.
    case single, fixed, ordered, shuffled

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Çalma"
    static let caseDisplayRepresentations: [RadioOrder: DisplayRepresentation] = [
        .single: "Tek radyo",
        .fixed: "Listeden, kendiliğinden değişmez",
        .ordered: "Sıralı geçiş",
        .shuffled: "Karışık geçiş",
    ]
}

/// Radyo widget'tan başlatıldıktan bu kadar sonra kapanır.
enum RadioSleep: String, AppEnum {
    case off, m15, m30, m45, h1, h2, h3, h4, h5, h8

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Uyku zamanlayıcısı"
    static let caseDisplayRepresentations: [RadioSleep: DisplayRepresentation] = [
        .off: "Kapalı", .m15: "15 dakika", .m30: "30 dakika", .m45: "45 dakika",
        .h1: "1 saat", .h2: "2 saat", .h3: "3 saat", .h4: "4 saat", .h5: "5 saat", .h8: "8 saat",
    ]

    var minutes: Int? {
        switch self {
        case .off: nil
        case .m15: 15
        case .m30: 30
        case .m45: 45
        case .h1: 60
        case .h2: 120
        case .h3: 180
        case .h4: 240
        case .h5: 300
        case .h8: 480
        }
    }
}

/// Uygulamadaki geçiş süreleriyle aynı.
enum RadioDuration: String, AppEnum {
    /// `off`: kendiliğinden geçmez. `automatic`: her radyo aşağıdaki sürelerden rastgele birini çalar. `song`: şarkı bitince geçer.
    case off, automatic, song, s5, s10, s20, halfMinute, s45, m1, m2, m3, m5, m10, m30, m45, h1, h2, h3, h4, h5, h8

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Süre"
    static let caseDisplayRepresentations: [RadioDuration: DisplayRepresentation] = [
        .off: "Kapalı", .automatic: "Otomatik (rastgele)", .song: "Otomatik (şarkı bitince)",
        .s5: "5 saniye", .s10: "10 saniye", .s20: "20 saniye", .halfMinute: "30 saniye",
        .s45: "45 saniye", .m1: "1 dakika", .m2: "2 dakika", .m3: "3 dakika", .m5: "5 dakika",
        .m10: "10 dakika", .m30: "30 dakika", .m45: "45 dakika", .h1: "1 saat", .h2: "2 saat", .h3: "3 saat", .h4: "4 saat",
        .h5: "5 saat", .h8: "8 saat",
    ]

    var seconds: Int {
        switch self {
        case .off, .automatic: RadioTour.automatic
        case .song: RadioTour.untilSongEnds
        case .s5: 5
        case .s10: 10
        case .s20: 20
        case .halfMinute: 30
        case .s45: 45
        case .m1: 60
        case .m2: 120
        case .m3: 180
        case .m5: 300
        case .m10: 600
        case .m30: 1800
        case .m45: 2700
        case .h1: 3600
        case .h2: 7200
        case .h3: 10800
        case .h4: 14400
        case .h5: 18000
        case .h8: 28800
        }
    }
}

/// Gezilecek radyolar: favoriler, ülke listeleri ve müzik türleri.
struct RadioListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radyolar"
    static let defaultQuery = RadioListQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init?(id: String) {
        guard let name = RadioTour.title(of: id) else { return nil }
        self.id = id
        self.name = name
    }
}

struct RadioListQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [RadioListEntity] { ids.compactMap(RadioListEntity.init) }

    func suggestedEntities() async throws -> [RadioListEntity] {
        let lists = [
            RadioTour.favorites, RadioTour.account, RadioTour.allWorld, RadioTour.world, RadioTour.allTurkey, RadioTour.turkey,
        ]
        // En altta ülkeler, radyosu çok olan başta. Birkaç radyosu olanlar listeyi uzatmasın diye alınmaz.
        let countries = (try? await RadioDirectory(http: WidgetFetcher()).countries()) ?? []
        let countryLists = countries.filter { $0.code != "TR" && $0.stationCount >= 20 }.map { RadioTour.list(ofCountry: $0.code) }
        // Türkçe türler önce, Türkçe popun altında onun alt türleri, sonra dünyanın türleri.
        let turkish = [RadioGenre.turkishPop.rawValue] + TurkishMix.allCases.map { RadioTour.list(of: $0) }
        let genres = RadioGenre.allCases.filter { $0 != .turkishPop }.map(\.rawValue)
        return (lists + turkish + genres + countryLists).compactMap(RadioListEntity.init)
    }
}

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radyo"
    static let defaultQuery = StationQuery()

    /// Radyonun bütün bilgisi, böylece seçim internetsiz de okunur.
    let id: String
    let name: String
    let country: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(country)")
    }

    init?(_ station: RadioStation) {
        guard let code = station.code else { return nil }
        id = code
        name = station.name
        country = AppLanguage.locale.localizedString(forRegionCode: station.country) ?? station.country
    }
}

struct StationQuery: EntityStringQuery {
    private var directory: RadioDirectory { RadioDirectory(http: WidgetFetcher()) }

    func entities(for ids: [String]) async throws -> [StationEntity] {
        ids.compactMap { RadioStation(code: $0).flatMap(StationEntity.init) }
    }

    func entities(matching text: String) async throws -> [StationEntity] {
        try await directory.stations(named: text).prefix(50).compactMap(StationEntity.init)
    }

    /// Türkiye'de ve dünyada çok dinlenenler. Kalanı aramayla bulunur.
    func suggestedEntities() async throws -> [StationEntity] {
        async let turkish = directory.stations(in: "TR")
        async let world = directory.worldwide(perCountry: 2)
        let stations = try await turkish.prefix(40) + world.filter { $0.country != "TR" }.prefix(40)
        return stations.compactMap(StationEntity.init)
    }
}

/// Uygulamada o an çalan veya en son dinlenen radyo ve şarkısı.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "simdiCalan", provider: NowPlayingProvider()) { entry in
            RadioWidgetView(entry: entry).containerBackground(for: .widget) { RadioBackground(entry: entry) }
        }
        .configurationDisplayName(tr("Şimdi çalan"))
        .description(tr("Radyoda çalan şarkı ve şarkıcı. Buradan durdurup yeniden çalabilirsin."))
        // Ana ekranda yeri yok, Radyo widget'ı aynı işi yapar.
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct RadioEntry: TimelineEntry {
    var date: Date
    var station: RadioStation?
    var song: String?
    var artist: String?
    var isOn = false
    var isMoving = false
    var isPinned = false
    var picture: Data?
    var emptyText = tr("Radyo listesi alınamadı")
    /// Radyolar sıralı veya karışık geziliyorsa.
    var tour: RadioTour?
    /// Çalan radyonun geldiği liste. Widget'ın listesinden değilse o listenin adı yazmaz.
    var list: String?
    /// Ayarda seçilen radyo. İleri düğmesiyle başkasına geçilmiş olabilir.
    var chosen: RadioStation?
    /// Uyku zamanlayıcısı, dakika.
    var sleep: Int?
    /// Kendiliğinden geçerken sıradaki radyolar.
    var next: [WidgetFeed.Next] = []

    init(date: Date = .now, station: RadioStation? = nil) {
        self.date = date
        self.station = station
    }

    init(_ playing: WidgetFeed.Playing) {
        date = .now
        station = playing.station
        song = playing.song
        artist = playing.artist
        isOn = playing.isOn
        isMoving = playing.isMoving ?? false
        isPinned = playing.isPinned ?? false
        list = playing.list
        picture = playing.picture
        next = playing.isOn ? playing.next ?? [] : []
    }

    /// Şimdi çalan ve vakti gelince görünecek sıradakiler.
    func timeline(refresh minutes: Double) -> Timeline<RadioEntry> {
        var entries = [self]
        for radio in next where radio.start > date {
            var entry = self
            entry.date = radio.start
            entry.station = radio.station
            entry.song = nil
            entry.artist = nil
            entry.picture = radio.picture
            entries.append(entry)
        }
        guard entries.count > 1, let last = entries.last else {
            return Timeline(entries: entries, policy: .after(.now.addingTimeInterval(minutes * 60)))
        }
        return Timeline(entries: entries, policy: .after(last.date.addingTimeInterval(5)))
    }

    /// Uygulama resmi veremediyse radyonun simgesini widget kendisi indirir.
    /// Çalarken uzun beklenmez: açılmayan simge yüzünden widget bir önceki radyoda kalırdı.
    func withLogo(within seconds: TimeInterval = 8) async -> RadioEntry {
        guard picture == nil, let logo = station?.logo else { return self }
        var entry = self
        entry.picture = await WidgetPicture.load(logo, width: 480, timeout: seconds)
        return entry
    }
}

private struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> RadioEntry { RadioEntry() }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RadioEntry) -> Void) {
        Task { completion(await Self.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RadioEntry>) -> Void) {
        // Şarkı değişince uygulama haber verir. Uygulama kapanırsa çeyrek saatte "durdu" görünür.
        Task { completion(await Self.entry().timeline(refresh: 15)) }
    }

    private static func entry() async -> RadioEntry {
        if let playing = await WidgetFeed.playing() { return await RadioEntry(playing).withLogo(within: 1) }
        var entry = RadioEntry()
        entry.emptyText = tr("Uygulamada bir radyo aç")
        return entry
    }
}

/// iPhone, "Widget'ı Düzenle"de seçim değişince yalnızca widget'ı yeniler. Çalan radyoyu uygulamanın da
/// yeni listeye geçirmesi için değişiklik burada fark edilir.
private enum RadioEdits {
    private static let key = "radyoSecimleri"

    /// Bu seçim ana ekrandaki radyo widget'larında daha önce yoktu.
    static func isNew(_ choice: RadioChoice) async -> Bool {
        let known = UserDefaults.standard.stringArray(forKey: key)
        // Yerinden kalkan seçimler unutulur, sonradan yeniden seçilince yine fark edilir.
        var now = Set(await configured() ?? known ?? [])
        let signature = choice.tour?.signature
        if let signature { now.insert(signature) }
        UserDefaults.standard.set(Array(now), forKey: key)
        guard let known, let signature else { return false }
        return !known.contains(signature)
    }

    private static func configured() async -> [String]? {
        await withCheckedContinuation { (continuation: CheckedContinuation<[String]?, Never>) in
            WidgetCenter.shared.getCurrentConfigurations { result in
                let widgets = try? result.get()
                continuation.resume(returning: widgets?.compactMap { $0.widgetConfigurationIntent(of: RadioChoice.self)?.tour?.signature })
            }
        }
    }
}

extension WidgetFeed {
    /// Uygulama açıksa yeni seçimi ona bildirir.
    fileprivate static func report(_ tour: RadioTour) async -> Bool {
        var address = URLComponents(string: "http://127.0.0.1:\(port)/")
        address?.queryItems = [URLQueryItem(name: choiceKey, value: tour.code)]
        guard let url = address?.url else { return false }
        return (try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2))) != nil
    }
}

private struct RadioProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadioEntry { RadioEntry() }

    func snapshot(for choice: RadioChoice, in context: Context) async -> RadioEntry { await entry(for: choice) }

    func timeline(for choice: RadioChoice, in context: Context) async -> Timeline<RadioEntry> {
        if await inTime(3, or: false, { await RadioEdits.isNew(choice) }), let tour = choice.tour, await WidgetFeed.report(tour) {
            // Uygulama yeni listenin ilk radyosuna geçsin.
            try? await Task.sleep(for: .seconds(1.5))
        }
        return await entry(for: choice).timeline(refresh: 30)
    }

    /// Radyo seçilmediyse Türkiye'de en çok dinlenen.
    private func entry(for choice: RadioChoice) async -> RadioEntry {
        await inTime(or: RadioEntry(station: choice.station.flatMap { RadioStation(code: $0.id) })) { await load(choice) }
    }

    private func load(_ choice: RadioChoice) async -> RadioEntry {
        if let tour = choice.tour {
            // Çalmıyorken son dinlenen değil, seçilen liste yazar.
            let playing = await WidgetFeed.playing().flatMap { $0.isOn ? $0 : nil }
            var entry = playing.map { RadioEntry($0) } ?? RadioEntry()
            entry.tour = tour
            entry.sleep = tour.sleep
            return await entry.withLogo(within: playing == nil ? 8 : 1)
        }
        var station = choice.station.flatMap { RadioStation(code: $0.id) }
        if station == nil { station = try? await RadioDirectory(http: WidgetFetcher()).stations(in: "TR").first }
        // Yalnızca başka bir tek radyolu widget'ın başlattığı radyo burada görünmez, o kendi widget'ındadır.
        if let playing = await WidgetFeed.playing(), playing.isOn,
            playing.station.id == station?.id || playing.startedBy == nil || playing.startedBy == station?.id
        {
            var entry = RadioEntry(playing)
            // Uygulamada açılan radyoda düğme seçili radyoyu başlatmaz, çalanı durdurur.
            if playing.startedBy != nil { entry.chosen = station }
            entry.sleep = choice.sleep.minutes
            return await entry.withLogo(within: 1)
        }
        var entry = RadioEntry(station: station)
        entry.sleep = choice.sleep.minutes
        return await entry.withLogo()
    }
}

/// Çalan radyonun resmi bütün widget'ı kaplar. Kare olmayan logo kırpılmaz, boşluğu bulanık hali doldurur.
/// Resmi olmayan radyoda ve henüz çalmayan listede adına göre değişen renkli bir zemin görünür.
private struct RadioBackground: View {
    let entry: RadioEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let image = entry.picture.flatMap(UIImage.init(data:)) {
            Color(.secondarySystemBackground)
                .overlay { Image(uiImage: image).resizable().scaledToFill().blur(radius: 20) }
                // Geniş boyda yazı solda, resim sağda durur.
                .overlay(alignment: family == .systemMedium ? .trailing : .center) { Image(uiImage: image).resizable().scaledToFit() }
                .overlay { LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom) }
                .clipped()
        } else if entry.hasColor {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.7, brightness: 0.75), Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.3)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .overlay(alignment: .topLeading) {
                Image(systemName: "radio.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.18))
                    .frame(width: 90).padding(12)
            }
        } else {
            Color(.secondarySystemBackground)
        }
    }

    /// Aynı ad her zaman aynı rengi alır.
    private var hue: Double {
        let name = entry.station?.name ?? entry.tour?.list ?? ""
        return Double(name.unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 360 }) / 360
    }
}

extension RadioEntry {
    fileprivate var hasColor: Bool { station != nil || tour != nil }
}

private struct RadioWidgetView: View {
    let entry: RadioEntry
    @Environment(\.widgetFamily) private var family
    /// Renkli ana ekran görünümünde iPhone zemini kaldırır, resim o zaman kartın içinde durur.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    private var isOnPicture: Bool { showsBackground && (entry.picture != nil || entry.hasColor) }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(entry.song ?? entry.station?.name ?? entry.tour.flatMap { RadioTour.title(of: $0.list) } ?? tr("Radyo"), systemImage: "radio")
        case .accessoryRectangular:
            HStack(spacing: 4) {
                playButton
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.song ?? entry.station?.name ?? entry.tour.flatMap { RadioTour.title(of: $0.list) } ?? tr("Radyo")).font(.headline)
                        .lineLimit(entry.song == nil ? 3 : 2)
                    if let artist = entry.artist { Text(artist) }
                    if entry.song != nil, entry.artist == nil, let station = entry.station { Text(station.name).foregroundStyle(.secondary) }
                }
            }
            .buttonStyle(.plain)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        default: card
        }
    }

    @ViewBuilder
    private var card: some View {
        if entry.station != nil || entry.tour != nil {
            let tourName = entry.tour.flatMap { RadioTour.title(of: $0.list) }
            let name = entry.station?.name ?? tourName ?? tr("Radyo")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    // Küçük boyda resme yer kalmaz.
                    if !isOnPicture, family != .systemSmall { picture }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                if let song = entry.song, !song.isEmpty {
                    Text(song).font(.headline).lineLimit(family == .systemSmall ? 3 : 2).minimumScaleFactor(0.6)
                    let artist = entry.artist.flatMap { $0.isEmpty ? nil : $0 }
                    if family == .systemSmall {
                        VStack(alignment: .leading, spacing: 0) {
                            if let artist { Text(artist) }
                            Text(name).foregroundStyle(.secondary)
                        }
                        .font(.caption).lineLimit(1).minimumScaleFactor(0.55)
                    } else {
                        if let artist { Text(artist).font(.subheadline).lineLimit(2).minimumScaleFactor(0.8) }
                        Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                } else {
                    Text(name).font(.headline).lineLimit(family == .systemSmall ? 3 : 2).minimumScaleFactor(0.6)
                    if entry.tour != nil {
                        if entry.station != nil { Text(entry.list == entry.tour?.list ? tourName ?? tr("Radyo") : tr("Çalıyor")).font(.caption).foregroundStyle(.secondary).lineLimit(family == .systemSmall ? 2 : 1).minimumScaleFactor(0.7) }
                    } else {
                        Text(entry.isOn ? tr("Çalıyor") : tr("Radyo")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                buttons
            }
            .foregroundStyle(isOnPicture ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.primary))
            .shadow(color: .black.opacity(isOnPicture ? 0.6 : 0), radius: 3)
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        } else {
            Label(entry.emptyText, systemImage: "radio").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Çalan radyoda kalma düğmesi. Listeli widget'ta hep durur, tek radyoda yalnızca radyolar kendiliğinden geçerken.
    private var hasPin: Bool { entry.tour != nil || entry.isOn && entry.isMoving }
    private var isPinned: Bool { entry.isOn ? entry.isPinned || !entry.isMoving : entry.tour?.isFixed ?? false }

    /// Yazının altında, küçük.
    private var buttons: some View {
        HStack(spacing: 0) {
            skipButton(tr("Önceki radyo"), symbol: "backward.fill", step: -1)
            if family == .systemSmall { Spacer(minLength: 0) }
            playButton
            if family == .systemSmall { Spacer(minLength: 0) }
            skipButton(tr("Sonraki radyo"), symbol: "forward.fill", step: 1)
            if hasPin {
                if family == .systemSmall { Spacer(minLength: 0) }
                Button(intent: PinRadio(entry.tour)) { symbol(isPinned ? "pin.fill" : "pin") }
                    .accessibilityLabel(isPinned ? tr("Geçişi sürdür") : tr("Geçişi durdur"))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOnPicture ? AnyShapeStyle(Color.white) : AnyShapeStyle(TintShapeStyle()))
    }

    @ViewBuilder
    private var playButton: some View {
        if let tour = entry.tour {
            Button(intent: ToggleRadioTour(tour)) { playSymbol }.accessibilityLabel(entry.isOn ? tr("Durdur") : tr("Çal"))
        } else if let station = entry.chosen ?? entry.station {
            Button(intent: ToggleRadio(station: station, sleep: entry.sleep)) { playSymbol }.accessibilityLabel(entry.isOn ? tr("Durdur") : tr("Çal"))
        }
    }

    private func skipButton(_ title: String, symbol name: String, step: Int) -> some View {
        Button(intent: SkipRadio(step, tour: entry.tour, station: entry.chosen ?? entry.station, sleep: entry.sleep)) { symbol(name) }.accessibilityLabel(title)
    }

    private var playSymbol: some View { symbol(entry.isOn ? "pause.fill" : "play.fill") }

    private var buttonWidth: CGFloat {
        if family == .accessoryRectangular { return 26 }
        return hasPin && family == .systemSmall ? 30 : 40
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.footnote).frame(width: buttonWidth, height: 28).contentShape(.rect)
    }

    private var pictureSize: CGFloat { family == .systemLarge ? 190 : 52 }

    @ViewBuilder
    private var picture: some View {
        if let image = entry.picture.flatMap(UIImage.init(data:)) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: pictureSize, height: pictureSize).clipShape(.rect(cornerRadius: 10))
        } else {
            Image(systemName: "radio").font(.title).foregroundStyle(.tint).frame(width: pictureSize, height: pictureSize)
        }
    }
}
