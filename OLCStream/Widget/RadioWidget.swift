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
        .configurationDisplayName("Radyo")
        .description("Uygulamayı açmadan radyo çalar. Radyo kendiliğinden değişmez, istersen üstündeki düğmeyle sıralı veya karışık geçişi aç. Radyoyu veya listeyi seçmek için uzun bas.")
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

    static var parameterSummary: some ParameterSummary {
        When(\RadioChoice.$order, .equalTo, RadioOrder.single) {
            Summary {
                \.$order
                \.$station
            }
        } otherwise: {
            Summary {
                \.$order
                \.$list
                \.$duration
            }
        }
    }

    /// Tek radyo seçiliyse boştur.
    var tour: RadioTour? {
        guard order != .single else { return nil }
        return RadioTour(list: list?.id ?? RadioTour.turkey, isShuffled: order == .shuffled, seconds: duration.seconds, stays: true)
    }
}

enum RadioOrder: String, AppEnum {
    case single, ordered, shuffled

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Çalma"
    static let caseDisplayRepresentations: [RadioOrder: DisplayRepresentation] = [
        .single: "Tek radyo",
        .ordered: "Liste, sırayla",
        .shuffled: "Liste, karışık sırayla",
    ]
}

/// Uygulamadaki geçiş süreleriyle aynı.
enum RadioDuration: String, AppEnum {
    case s5, s10, s20, halfMinute, s45, m1, m2, m3, m5, m10, m30, m45, h1, h2, h3, h4, h5

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Süre"
    static let caseDisplayRepresentations: [RadioDuration: DisplayRepresentation] = [
        .s5: "5 saniye", .s10: "10 saniye", .s20: "20 saniye", .halfMinute: "30 saniye",
        .s45: "45 saniye", .m1: "1 dakika", .m2: "2 dakika", .m3: "3 dakika", .m5: "5 dakika",
        .m10: "10 dakika", .m30: "30 dakika", .m45: "45 dakika", .h1: "1 saat", .h2: "2 saat", .h3: "3 saat", .h4: "4 saat",
        .h5: "5 saat",
    ]

    var seconds: Int {
        switch self {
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
        ([RadioTour.favorites, RadioTour.turkey, RadioTour.world] + RadioGenre.allCases.map(\.rawValue)).compactMap(RadioListEntity.init)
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
        country = Locale(identifier: "tr").localizedString(forRegionCode: station.country) ?? station.country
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
        .configurationDisplayName("Şimdi çalan")
        .description("Radyoda çalan şarkı ve şarkıcı. Buradan durdurup yeniden çalabilirsin.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

/// Radyo çalmıyorken karışık/sıralı veya süre seçimi. Uygulama açılmaz, widget kendisi saklar.
struct SetRadioTour: AppIntent {
    static let title: LocalizedStringResource = "Radyo geçişini seç"
    static let isDiscoverable = false

    @Parameter(title: "Liste")
    var list: String

    @Parameter(title: "Karışık")
    var isShuffled: Bool

    @Parameter(title: "Süre")
    var seconds: Int

    @Parameter(title: "Kendiliğinden değişmez", default: true)
    var stays: Bool

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
        stays = tour.isFixed
    }

    func perform() async throws -> some IntentResult {
        TourSetting.choose(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds, stays: stays))
        return .result()
    }
}

/// Widget'ın üstündeki düğmelerle yapılan seçim. "Widget'ı Düzenle" sonradan değişirse o geçerli olur.
private struct TourSetting: Codable {
    var configured: RadioTour
    var chosen: RadioTour?
    /// Uygulamadan en son alınan değişiklik, ikinci kez uygulanmasın.
    var received: RadioTour?

    static func current(_ configured: RadioTour, received: RadioTour?) -> RadioTour {
        var setting = saved(configured.list) ?? TourSetting(configured: configured)
        if setting.configured != configured {
            setting.configured = configured
            setting.chosen = nil
        }
        if let received, received.stays != nil, received.list == configured.list, received != setting.received {
            setting.received = received
            setting.chosen = received
        }
        setting.save()
        return setting.chosen ?? configured
    }

    static func choose(_ tour: RadioTour) {
        var setting = saved(tour.list) ?? TourSetting(configured: tour)
        setting.chosen = tour
        setting.save()
    }

    private static func key(_ list: String) -> String { "radyoGecisi-\(list)" }

    private static func saved(_ list: String) -> TourSetting? {
        UserDefaults.standard.data(forKey: key(list)).flatMap { try? JSONDecoder().decode(TourSetting.self, from: $0) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key(configured.list))
    }
}

struct RadioEntry: TimelineEntry {
    let date: Date
    var station: RadioStation?
    var song: String?
    var artist: String?
    var isOn = false
    var picture: Data?
    var emptyText = "Radyo listesi alınamadı"
    /// Radyolar sıralı veya karışık geziliyorsa.
    var tour: RadioTour?
    /// Ayarda seçilen radyo. İleri düğmesiyle başkasına geçilmiş olabilir.
    var chosen: RadioStation?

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
        picture = playing.picture
    }

    /// Uygulama resmi veremediyse radyonun simgesini widget kendisi indirir.
    func withLogo() async -> RadioEntry {
        guard picture == nil, let logo = station?.logo else { return self }
        var entry = self
        entry.picture = await WidgetPicture.load(logo, width: 480)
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
        Task { completion(Timeline(entries: [await Self.entry()], policy: .after(.now.addingTimeInterval(15 * 60)))) }
    }

    private static func entry() async -> RadioEntry {
        if let playing = await WidgetFeed.current().playing { return await RadioEntry(playing).withLogo() }
        var entry = RadioEntry()
        entry.emptyText = "Uygulamada bir radyo aç"
        return entry
    }
}

private struct RadioProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadioEntry { RadioEntry() }

    func snapshot(for choice: RadioChoice, in context: Context) async -> RadioEntry { await entry(for: choice) }

    func timeline(for choice: RadioChoice, in context: Context) async -> Timeline<RadioEntry> {
        Timeline(entries: [await entry(for: choice)], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    /// Radyo seçilmediyse Türkiye'de en çok dinlenen.
    private func entry(for choice: RadioChoice) async -> RadioEntry {
        if let tour = choice.tour {
            // Çalmıyorken son dinlenen değil, seçilen liste yazar.
            let feed = await WidgetFeed.current()
            let playing = feed.playing.flatMap { $0.isOn ? $0 : nil }
            var entry = playing.map { RadioEntry($0) } ?? RadioEntry()
            entry.tour = TourSetting.current(tour, received: feed.tour)
            return await entry.withLogo()
        }
        var station = choice.station.flatMap { RadioStation(code: $0.id) }
        if station == nil { station = try? await RadioDirectory(http: WidgetFetcher()).stations(in: "TR").first }
        if let playing = await WidgetFeed.current().playing, playing.isOn, playing.station.id == station?.id || playing.startedBy != nil && playing.startedBy == station?.id {
            var entry = RadioEntry(playing)
            entry.chosen = station
            return await entry.withLogo()
        }
        return await RadioEntry(station: station).withLogo()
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

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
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
            Label(entry.song ?? entry.station?.name ?? "Radyo", systemImage: "radio")
        case .accessoryRectangular:
            HStack {
                playButton
                VStack(alignment: .leading) {
                    Text(entry.song ?? entry.station?.name ?? entry.tour.flatMap { RadioTour.title(of: $0.list) } ?? "Radyo").font(.headline)
                    if let artist = entry.artist { Text(artist) }
                    if entry.song != nil, let station = entry.station { Text(station.name).foregroundStyle(.secondary) }
                }
            }
            .buttonStyle(.plain)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        default: card
        }
    }

    @ViewBuilder
    private var card: some View {
        if entry.station != nil || entry.tour != nil {
            let tourName = entry.tour.flatMap { RadioTour.title(of: $0.list) }
            let name = entry.station?.name ?? tourName ?? "Radyo"
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    // Küçük boyda üst satır düğmelerindir.
                    if !isOnPicture, family != .systemSmall { picture }
                    Spacer(minLength: 0)
                    HStack(spacing: family == .systemSmall ? 6 : 14) {
                        skipButton("Önceki radyo", symbol: "backward.fill", step: -1)
                        playButton
                        skipButton("Sonraki radyo", symbol: "forward.fill", step: 1)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isOnPicture ? AnyShapeStyle(Color.white) : AnyShapeStyle(TintShapeStyle()))
                }
                Spacer(minLength: 0)
                if let song = entry.song, !song.isEmpty {
                    Text(song).font(.headline).lineLimit(1)
                    let artist = entry.artist.flatMap { $0.isEmpty ? nil : $0 }
                    if family == .systemSmall, entry.tour != nil {
                        // Altta düğmeler olduğu için küçük boyda tek satır kalır.
                        Text([artist, name].compactMap(\.self).joined(separator: " · ")).font(.caption).lineLimit(1)
                    } else {
                        if let artist { Text(artist).font(.subheadline).lineLimit(1) }
                        Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    Text(name).font(.headline).lineLimit(entry.tour == nil ? 2 : 1)
                    if entry.tour != nil {
                        if entry.station != nil, let tourName { Text(tourName).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    } else {
                        Text(entry.isOn ? "Çalıyor" : "Radyo").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let tour = entry.tour { tourButtons(tour) }
            }
            .foregroundStyle(isOnPicture ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.primary))
            .shadow(color: .black.opacity(isOnPicture ? 0.6 : 0), radius: 3)
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        } else {
            Label(entry.emptyText, systemImage: "radio").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var playButton: some View {
        if let tour = entry.tour {
            Button(intent: ToggleRadioTour(tour)) { playSymbol }.accessibilityLabel(entry.isOn ? "Durdur" : "Çal")
        } else if let station = entry.chosen ?? entry.station {
            Button(intent: ToggleRadio(station: station)) { playSymbol }.accessibilityLabel(entry.isOn ? "Durdur" : "Çal")
        }
    }

    private func skipButton(_ title: String, symbol name: String, step: Int) -> some View {
        Button(intent: SkipRadio(step, tour: entry.tour, station: entry.chosen ?? entry.station)) { symbol(name) }.accessibilityLabel(title)
    }

    /// Sabit, sıralı veya karışık. Süre yalnızca radyo kendiliğinden değişiyorken görünür.
    private func tourButtons(_ tour: RadioTour) -> some View {
        HStack(spacing: 8) {
            tourButton(tour.withNextMode) {
                Label(
                    tour.isFixed ? "Sabit" : tour.isShuffled ? "Karışık" : "Sıralı",
                    systemImage: tour.isFixed ? "pin.fill" : tour.isShuffled ? "shuffle" : "list.number")
            }
            .accessibilityHint("Sabit, sıralı ve karışık arasında geçer")
            if !tour.isFixed {
                tourButton(tour.withNextDuration) { Label(tour.shortDuration, systemImage: "timer") }
                    .accessibilityHint("Geçiş süresini değiştirir")
            }
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    @ViewBuilder
    private func tourButton(_ next: RadioTour, @ViewBuilder label: () -> some View) -> some View {
        let content = label()
            .labelStyle(TightLabel())
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: family == .systemSmall ? .infinity : 110, minHeight: 28)
            .background(isOnPicture ? AnyShapeStyle(Color.black.opacity(0.45)) : AnyShapeStyle(TintShapeStyle().opacity(0.2)), in: .capsule)
            .contentShape(.capsule)
        // Çalarken değişikliği uygulama yapar, çalmıyorken widget kendisi saklar.
        if entry.isOn {
            Button(intent: ChangeRadioTour(next)) { content }
        } else {
            Button(intent: SetRadioTour(next)) { content }
        }
    }

    private var playSymbol: some View { symbol(entry.isOn ? "pause.fill" : "play.fill") }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(family == .systemSmall ? .body : .title3).frame(width: buttonSize, height: buttonSize)
            .background(isOnPicture ? AnyShapeStyle(Color.black.opacity(0.45)) : AnyShapeStyle(TintShapeStyle().opacity(0.2)), in: .circle)
    }

    /// Küçük boyda üç düğme yan yana sığar.
    private var buttonSize: CGFloat { family == .systemSmall ? 38 : 44 }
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
