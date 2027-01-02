import AppIntents
@preconcurrency import CoreLocation
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

/// Bulunulan veya yazılan yerin şimdiki havası.
struct WeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "hava", intent: WeatherChoice.self, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
                .modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Hava durumu"))
        .description(tr("Bulunduğun yerin havası. Orta boyda üstündeki iki düğmeyle saatlik ve günlük tahmin arasında geçilir, büyük boyda ikisi birlikte durur. Evini seçmek için widget'a uzun bas."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct WeatherChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hava durumu"

    @Parameter(title: "Konum")
    var location: WeatherPlace?

    @Parameter(title: "Arka plan", default: .sky)
    var background: WeatherBackground

    @Parameter(title: "Simge stili", default: .filled)
    var symbols: WeatherSymbols

    @Parameter(title: "İki saatte bir", default: false)
    var isEveryTwoHours: Bool

    /// Adı değişince eski seçim sıfırlanır, küçük boy herkeste şimdiki havayla açılır. Tahminin ayrı widget'ı var.
    @Parameter(title: "Küçük boyda", default: .now)
    var smallView: SmallWeather

    @Parameter(title: "Ne göstersin", default: .range)
    var lock: LockWeather

    /// Kilit ekranında yer ve gösterilecek bilgi seçilir, zemini ve simge rengini iPhone belirler.
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemSmall) {
            Summary {
                \.$location
                \.$background
                \.$symbols
                \.$isEveryTwoHours
                \.$smallView
            }
        } otherwise: {
            When(widgetFamily: .equalTo, .systemMedium) {
                Summary {
                    \.$location
                    \.$background
                    \.$symbols
                    \.$isEveryTwoHours
                }
            } otherwise: {
                When(widgetFamily: .equalTo, .systemLarge) {
                    Summary {
                        \.$location
                        \.$background
                        \.$symbols
                        \.$isEveryTwoHours
                    }
                } otherwise: {
                    Summary {
                        \.$location
                        \.$lock
                    }
                }
            }
        }
    }
}

enum SmallWeather: String, AppEnum {
    case now, forecast

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Küçük boyda"
    static let caseDisplayRepresentations: [SmallWeather: DisplayRepresentation] = [
        .now: "Şimdiki hava", .forecast: "Saatlik ve günlük",
    ]
}

enum WeatherSymbols: String, AppEnum {
    case standard, filled, outlined

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Simge stili"
    static let caseDisplayRepresentations: [WeatherSymbols: DisplayRepresentation] = [
        .standard: "Varsayılan (renkli)", .filled: "Doldurulmuş", .outlined: "Konturlu",
    ]
}

enum WeatherBackground: String, AppEnum {
    case standard, plain, dynamic, sky, system, glass, smoke, iceGlass, purpleGlass
    case sunny, warm, rain, navy, light, cloudy, night, black
    case turquoise, green, pink, red, brown

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Arka plan"
    static let caseDisplayRepresentations: [WeatherBackground: DisplayRepresentation] = [
        .standard: "Varsayılan", .plain: "Sade", .dynamic: "Dinamik", .sky: "Gökyüzü resmi", .system: "Sistem",
        .glass: "Şeffaf cam", .smoke: "Füme cam", .iceGlass: "Buz mavisi cam", .purpleGlass: "Mor cam", .sunny: "Güneşli turuncu", .warm: "Sıcak turuncu",
        .rain: "Yağmur mavisi", .navy: "Yağmur laciverti", .light: "Açık mavi", .cloudy: "Bulut grisi", .night: "Gece moru",
        .black: "Derin siyah",
        .turquoise: "Turkuaz", .green: "Orman yeşili", .pink: "Pembe", .red: "Kırmızı", .brown: "Kahverengi",
    ]

    /// iPhone normal görünümde widget'ın arkasını göstermez, cam yalnızca çizilir. Ana ekran "Saydam" seçilince zemini iOS kaldırır.
    var isGlass: Bool { [.glass, .smoke, .iceGlass, .purpleGlass].contains(self) }

    /// Dinamikte renk havaya ve gündüz geceye göre seçilir.
    func colors(for weather: Weather) -> [Color] {
        let tones = self == .dynamic ? Self.matching(weather).tones : self.tones
        return [Self.color(tones.top), Self.color(tones.bottom)]
    }

    private static func color(_ code: UInt32) -> Color {
        let red = Double((code >> 16) & 0xFF)
        let green = Double((code >> 8) & 0xFF)
        let blue = Double(code & 0xFF)
        return Color(red: red / 255, green: green / 255, blue: blue / 255)
    }

    private var tones: (top: UInt32, bottom: UInt32) {
        switch self {
        case .sky, .dynamic: (0x1F335C, 0x1F335C)
        case .sunny: (0xF86046, 0xF8C600)
        case .warm: (0x9F1D35, 0xE0602A)
        case .rain: (0x33389E, 0x3F84C6)
        case .navy: (0x0D1B45, 0x254C86)
        case .light: (0x2472BE, 0x4C9BD6)
        case .cloudy: (0x475263, 0x707D90)
        case .night: (0x47199C, 0x9620B0)
        case .glass: (0x59646F, 0x39414A)
        case .smoke: (0x3B3E44, 0x17181A)
        case .iceGlass: (0x3C779F, 0x244B69)
        case .purpleGlass: (0x67489A, 0x38255E)
        case .turquoise: (0x0B6E74, 0x14898A)
        case .green: (0x14532D, 0x2F8050)
        case .pink: (0xA8286F, 0xD0528E)
        case .red: (0x8E1420, 0xC9303A)
        case .brown: (0x4A2F1F, 0x8A5E3F)
        case .standard, .plain: (0x2F3340, 0x1F222F)
        case .system, .black: (0, 0)
        }
    }

    private static func matching(_ weather: Weather) -> WeatherBackground {
        switch weather.code {
        case 51...: weather.isDay ? .rain : .navy
        case 3...: weather.isDay ? .cloudy : .night
        default: weather.isDay ? .sunny : .night
        }
    }
}

/// Widget'taki saatlik ve günlük düğmeleri.
struct ShowWeatherDays: AppIntent {
    static let title: LocalizedStringResource = "Saatlik veya günlük tahmin"
    static let isDiscoverable = false
    private static let key = "havaGunluk"

    static var isDaily: Bool { UserDefaults.standard.bool(forKey: key) }

    @Parameter(title: "Günlük")
    var isDaily: Bool

    init() {}
    init(isDaily: Bool) { self.isDaily = isDaily }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(isDaily, forKey: Self.key)
        return .result()
    }
}

/// Alınan havalar. Bütün hava widget'ları buradan okur, telefonda durur. Aynı anda soranlar tek cevabı bekler.
private actor WeatherMemory {
    static let shared = WeatherMemory()
    private var kept: [WeatherReading]?
    private var asking: [(latitude: Double, longitude: Double, task: Task<WeatherReading?, Never>)] = []

    private static let file = URL.cachesDirectory.appending(path: "widget-hava.json")

    /// `isHere`: yer telefonun konumu, uygulama açıksa onun gösterdiği derece alınır.
    func reading(latitude: Double, longitude: Double, isHere: Bool) async -> WeatherReading? {
        guard let found = await shared(latitude: latitude, longitude: longitude) else { return nil }
        guard isHere, let app = await WidgetFeed.appWeather(), found.leadDate != app.date else { return found }
        let followed = found.following(app.weather, from: app.date)
        keep(followed)
        return followed
    }

    private func shared(latitude: Double, longitude: Double) async -> WeatherReading? {
        let near = all().filter { $0.isNear(latitude: latitude, longitude: longitude) }.max { $0.date < $1.date }
        if let near, near.isCurrent(at: .now) { return near }
        if let same = asking.first(where: { $0.latitude == latitude && $0.longitude == longitude }) {
            return await same.task.value ?? usable(near)
        }
        let task = Task { await Self.ask(latitude: latitude, longitude: longitude) }
        asking.append((latitude, longitude, task))
        let found = await task.value
        asking.removeAll { $0.latitude == latitude && $0.longitude == longitude }
        // Beklerken yakındaki başka bir yer için hava geldiyse ikisi de onu göstersin.
        let other = all().first { $0.isNear(latitude: latitude, longitude: longitude) && $0.isCurrent(at: .now) }
        if let other { return other }
        guard let found else { return usable(near) }
        let carried = found.carrying(from: near)
        keep(carried)
        return carried
    }

    private func usable(_ reading: WeatherReading?) -> WeatherReading? {
        reading.flatMap { $0.isUsable(at: .now) ? $0 : nil }
    }

    private func all() -> [WeatherReading] {
        if let kept { return kept }
        let data = try? Data(contentsOf: Self.file)
        let read = data.flatMap { try? JSONDecoder().decode([WeatherReading].self, from: $0) } ?? []
        kept = read
        return read
    }

    private func keep(_ reading: WeatherReading) {
        let others = all().filter { $0.isUsable(at: .now) && !$0.isNear(latitude: reading.latitude, longitude: reading.longitude) }
        let new = [reading] + others.prefix(5)
        kept = new
        try? JSONEncoder().encode(new).write(to: Self.file, options: .atomic)
    }

    private static func ask(latitude: Double, longitude: Double) async -> WeatherReading? {
        async let details = try? WeatherDetails.load(latitude: latitude, longitude: longitude, http: WidgetFetcher())
        async let rain = try? RainForecast.load(latitude: latitude, longitude: longitude, length: 168, asksMET: true, http: WidgetFetcher())
        let report = await WeatherProvider.current(
            latitude: latitude, longitude: longitude, chosen: nil, keys: [:], http: WidgetFetcher())
        guard let report else { return nil }
        let corrected = await details?.corrected(by: report.correction, current: report.weather)
        return WeatherReading(
            latitude: latitude, longitude: longitude, date: .now, weather: report.weather, rain: await rain, details: corrected)
    }
}

/// Telefonun yeri. Widget izin soramaz, uygulamada verilen izni kullanır.
@MainActor
final class WidgetLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    static func current() async -> CLLocation? {
        await WidgetLocation().find()
    }

    private func find() async -> CLLocation? {
        guard Self.isAllowed(manager) else {
            Self.last = nil
            return nil
        }
        // İzin varken de iPhone konumu widget'a her an vermez, o zaman son bilinen yer kullanılır.
        guard manager.isAuthorizedForWidgetUpdates else { return manager.location ?? Self.last }
        let found = await ask()
        if let found { Self.last = found }
        return found ?? Self.last
    }

    /// Konum neden yok, kısa ve ne yapılacağını söyler.
    static var missingText: String {
        let manager = CLLocationManager()
        if !isAllowed(manager) { return tr("Konum izni yok. Uygulamada Hava sayfasını açıp izin ver") }
        if !manager.isAuthorizedForWidgetUpdates { return tr("iPhone Ayarları'nda Olc Stream'in konumunu widget'lar için de aç") }
        return tr("Konum bulunamadı. Birazdan yeniden denenir")
    }

    private static func isAllowed(_ manager: CLLocationManager) -> Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    /// Son bilinen yer, yaklaşık bir kilometreye yuvarlanır. Yalnızca telefonda, widget'ın kendi kaydında durur.
    private static var last: CLLocation? {
        get {
            guard let spot = UserDefaults.standard.array(forKey: "sonKonum") as? [Double], spot.count == 2 else { return nil }
            return CLLocation(latitude: spot[0], longitude: spot[1])
        }
        set {
            let spot = newValue.map { [$0.coordinate.latitude, $0.coordinate.longitude].map { ($0 * 100).rounded() / 100 } }
            UserDefaults.standard.set(spot, forKey: "sonKonum")
        }
    }

    private func ask() async -> CLLocation? {
        if let known = manager.location, -known.timestamp.timeIntervalSinceNow < 30 * 60 { return known }
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
        let timeout = Task {
            try? await Task.sleep(for: .seconds(8))
            finish(manager.location)
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.requestLocation()
        }
    }

    private func finish(_ location: CLLocation?) {
        waiting?.resume(returning: location)
        waiting = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        MainActor.assumeIsolated { finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Yeni konum gelmese de iPhone'un bildiği eski konum işe yarar.
        MainActor.assumeIsolated { finish(self.manager.location) }
    }
}

extension WidgetFeed {
    /// Uygulama çalışmıyorsa veya havası yarım saatten eskiyse boştur.
    fileprivate static func appWeather() async -> AppWeather? {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(weatherPath)") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
        guard let answer = try? await URLSession.shared.data(for: request).0,
            let found = try? JSONDecoder().decode(AppWeather.self, from: answer), Date.now.timeIntervalSince(found.date) < 30 * 60
        else { return nil }
        return found
    }
}

struct WeatherEntry: TimelineEntry {
    var date: Date
    var place: String?
    /// Yer telefonun konumundan geldi.
    var isHere = false
    var weather: Weather?
    var rain: RainForecast?
    /// Şu anki havada yağış varsa bu saate kadar yağıyor sayılır, saatlik tahmin bunu kaçırabilir.
    var wetUntil: Date?
    var sun: SunPhase?
    var details: WeatherDetails?
    var background = WeatherBackground.sky
    var symbols = WeatherSymbols.filled
    var isEveryTwoHours = false
    var isDaily = false
    var small = SmallWeather.now
    var lock = LockWeather.range
    /// Yalnızca tahmin widget'ının kilit ekranındaki halinde doludur.
    var lockForecast: LockForecast?
    /// Saatlik ayrıntı widget'ının ikinci satırı.
    var extra = WeatherExtra.uv
    var emptyText = tr("Uzun bas, Widget'ı Düzenle'den yerini seç")
}

extension WeatherEntry {
    /// Hava widget'ları aynı anda yenilenir, bulunamayan hava on dakika sonra yeniden sorulur.
    var refresh: TimelineReloadPolicy {
        .after(weather == nil ? .now.addingTimeInterval(10 * 60) : WeatherReading.nextTurn(after: .now))
    }
}

struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now) }

    func snapshot(for choice: WeatherChoice, in context: Context) async -> WeatherEntry { await entry(for: choice) }

    func timeline(for choice: WeatherChoice, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await entry(for: choice)
        return Timeline(entries: [entry], policy: entry.refresh)
    }

    func entry(for choice: WeatherChoice) async -> WeatherEntry {
        var entry = await inTime(or: WeatherEntry(date: .now, emptyText: tr("Hava alınamadı"))) { await load(choice) }
        entry.background = choice.background
        entry.symbols = choice.symbols
        entry.isEveryTwoHours = choice.isEveryTwoHours
        entry.isDaily = ShowWeatherDays.isDaily
        entry.small = choice.smallView
        entry.lock = choice.lock
        return entry
    }

    private func load(_ choice: WeatherChoice) async -> WeatherEntry {
        var entry = WeatherEntry(date: .now)
        let place = choice.location ?? .current
        guard let location = await place.location() else {
            entry.emptyText = await place.isCurrent
                ? WidgetLocation.missingText : tr("\(place.id) bulunamadı. Uzun bas, başka bir yer seç")
            return entry
        }
        entry.isHere = place.isCurrent
        entry.place = await place.isCurrent ? Self.district(at: location) ?? tr("Bulunduğun yer") : place.id
        await load(location, into: &entry)
        return entry
    }

    private func load(_ location: CLLocation, into entry: inout WeatherEntry) async {
        let (latitude, longitude) = (location.coordinate.latitude, location.coordinate.longitude)
        guard let reading = await WeatherMemory.shared.reading(latitude: latitude, longitude: longitude, isHere: entry.isHere) else {
            entry.emptyText = tr("Hava alınamadı")
            return
        }
        entry.weather = reading.weather.lit(latitude: latitude, longitude: longitude)
        entry.details = reading.details
        entry.rain = reading.rain
        if reading.weather.isWet { entry.wetUntil = reading.date.addingTimeInterval(60 * 60) }
        entry.sun = SunPhase(latitude: latitude, longitude: longitude, at: .now)
    }

    /// Uygulamadaki gibi il yerine ilçe. iPhone adı her sorulduğunda vermez, o zaman son bilinen ad yazılır.
    static func district(at location: CLLocation) async -> String? {
        let known = UserDefaults.standard.dictionary(forKey: "sonIlce")
        let name = known?["ad"] as? String
        var distance = Double.infinity
        if let latitude = known?["enlem"] as? Double, let longitude = known?["boylam"] as? Double {
            distance = location.distance(from: CLLocation(latitude: latitude, longitude: longitude))
        }
        if let name, distance < 1_500 { return name }
        let found = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let province = found?.administrativeArea
        let district = [found?.subAdministrativeArea, found?.locality, found?.subLocality].compactMap { $0 }.first { $0 != province } ?? province
        guard let district else { return distance < 10_000 ? name : nil }
        let spot = [location.coordinate.latitude, location.coordinate.longitude].map { ($0 * 100).rounded() / 100 }
        UserDefaults.standard.set(["ad": district, "enlem": spot[0], "boylam": spot[1]] as [String: Any], forKey: "sonIlce")
        return district
    }
}

/// Havaya ve gündüz geceye göre değişen gökyüzü resmi (Tasarim/hava/sky.py üretir). Üstündeki yazı hep beyazdır.
struct WeatherSky: ViewModifier {
    let weather: Weather?
    let sun: SunPhase?
    let background: WeatherBackground

    func body(content: Content) -> some View {
        if let weather, background != .system {
            content
                .environment(\.colorScheme, .dark)
                .shadow(color: .black.opacity(0.45), radius: 3)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: background.colors(for: weather), startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { if background.isGlass { GlassShine() } }
                        .overlay(alignment: .top) {
                            if let picture {
                                // Güneş ve ay üsttedir, geniş boyda kırpılmasın.
                                GeometryReader { space in
                                    Image(uiImage: picture).resizable().scaledToFill()
                                        .frame(width: space.size.width, height: space.size.height, alignment: .top).clipped()
                                }
                            }
                        }
                        .accessibilityHidden(true)
                }
        } else {
            content.containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
    }

    private var picture: UIImage? {
        guard background == .sky else { return nil }
        return weather.flatMap { Bundle.main.path(forResource: $0.pictureName(sun: sun), ofType: "jpg") }.flatMap(UIImage.init(contentsOfFile:))
    }
}

/// Camın üstten vuran ışığı ve parlak kenarı.
private struct GlassShine: View {
    var body: some View {
        LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.03), .clear], startPoint: .top, endPoint: .bottom)
        ContainerRelativeShape()
            .strokeBorder(
                LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.5)
    }
}

struct WeatherWidgetView: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        switch family {
        case .accessoryInline:
            if let lockFact { Label(lockFact.text, systemImage: lockFact.symbol) } else { Text(tr("Hava")) }
        case .accessoryCircular:
            LockCircle(fact: lockFact)
        case .accessoryRectangular where entry.lockForecast != nil && entry.details != nil:
            lockForecast
        case .accessoryRectangular:
            // Simge ilk satırdadır, yanda durunca alttaki yazılara yer kalmıyordu.
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: lockFact?.symbol ?? "cloud.sun")
                    Text(lockFact?.text ?? "–")
                }
                .font(.headline)
                if let title = lockFact?.title, !title.isEmpty { Text(title) }
                ViewThatFits(in: .horizontal) {
                    Text([entry.place ?? tr("Yerini seç"), rainText].compactMap { $0 }.joined(separator: " · "))
                    Text(entry.place ?? tr("Yerini seç"))
                }
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium, .systemLarge: wide
        default: if entry.small == .forecast, entry.details != nil { wide } else { small }
        }
    }

    @ViewBuilder
    private var lockForecast: some View {
        if let details = entry.details {
            VStack(spacing: 1) {
                if entry.lockForecast == .daily {
                    let days = Array(details.days.prefix(5))
                    TemperatureLine(points: days.map { TemperatureLine.Point(temperature: $0.high, symbol: $0.weather.symbol) }, fontSize: 11)
                    labels(days.enumerated().map { index, day in index == 0 ? tr("Bugün") : day.start.formatted(style(details).weekday(.abbreviated)) })
                } else {
                    let step = entry.isEveryTwoHours ? 2 : 1
                    let hours = Array(details.hours.enumerated().filter { $0.offset % step == 0 }.map(\.element).prefix(4))
                    TemperatureLine(
                        points: hours.map { TemperatureLine.Point(temperature: $0.weather.temperature, symbol: $0.weather.symbol) }, fontSize: 11)
                    labels(hours.enumerated().map { index, hour in
                        index == 0 ? tr("Şimdi") : hour.start.formatted(style(details).hour(.twoDigits(amPM: .omitted)))
                    })
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    /// Seçilen bilgi gelmediyse sıcaklık ve hava.
    private var lockFact: LockFact? { LockFact(entry.lock, entry: entry) ?? entry.weather.map { LockFact($0) } }

    /// Sistem zemini açık renk olabilir, öbürlerinde yazı beyazdır.
    private var ink: Color { entry.background == .system ? .primary : .white }

    private func symbol(_ weather: Weather) -> String {
        entry.symbols == .outlined ? weather.symbol.replacingOccurrences(of: ".fill", with: "") : weather.symbol
    }

    /// Açık renk olabilen sistem zemininde beyaz bulut seçilmez, orada simge tek renk kalır.
    private var isColored: Bool { entry.isColored }

    private var rainText: String? { entry.rain?.chance.map { tr("Yağış %\($0)") } }

    private var windText: String? {
        (entry.details?.wind ?? entry.weather?.wind).map { tr("\(Int($0.rounded())) km/sa") }
    }

    private var warning: WeatherDetails.Warning? { entry.details?.warnings.first }

    /// Apple'ın havasındaki gibi yerin adı, telefonun konumuysa yanında oku.
    private func placeName(_ place: String) -> some View {
        HStack(spacing: 4) {
            Text(place)
            if entry.isHere { Image(systemName: "location.fill").imageScale(.small).accessibilityLabel(tr("Mevcut konum")) }
        }
    }

    /// Küçük boyun başlığı: üstte bütün genişlikte yer, altında sıcaklık ve düğmeler.
    private func shortTitle(_ weather: Weather, place: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            placeName(place).font(.caption.weight(.medium))
            HStack(spacing: 4) {
                Text(weather.temperatureText).font(.title3.weight(.medium))
                if let warning {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption)
                        .foregroundStyle(entry.background == .system ? Color.orange : .yellow).accessibilityLabel(warning.kind.title)
                }
                Spacer(minLength: 0)
                if entry.details != nil { switcher }
            }
        }
    }

    @ViewBuilder
    private var wide: some View {
        if let weather = entry.weather, let place = entry.place {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: family == .systemSmall ? .center : .top) {
                    if family == .systemSmall {
                        shortTitle(weather, place: place)
                    } else {
                      VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            if entry.isHere {
                                Image(systemName: "location.fill").font(.caption).accessibilityLabel(tr("Mevcut konum"))
                            }
                            Text("\(place) \(weather.temperatureText)").font(.headline)
                        }
                        if let warning {
                            Label(warning.kind.title, systemImage: "exclamationmark.triangle.fill").font(.caption.weight(.semibold)).foregroundStyle(entry.background == .system ? Color.orange : .yellow)
                        } else if let details = entry.details, showsRain(details) {
                            Label(RainChart.title(details.rainRates), systemImage: "cloud.rain").font(.caption).labelStyle(TightLabel())
                        } else {
                            Text(weather.summary).font(.caption).foregroundStyle(entry.sunColor(true) ?? ink.opacity(0.85))
                        }
                      }
                    }
                    Spacer(minLength: 0)
                    if entry.details != nil, family == .systemMedium { switcher }
                }
                if let details = entry.details {
                    if family == .systemLarge {
                        large(details)
                    } else if entry.isDaily {
                        days(details)
                    } else if showsRain(details) {
                        HStack(spacing: 14) {
                            RainChart(rates: details.rainRates, height: nil, color: entry.background == .system ? .blue : .white, labelFont: .caption2)
                                .padding(.top, 6)
                            VStack(spacing: 4) { hours(details) }
                        }
                    } else {
                        hours(details)
                    }
                } else {
                    Spacer(minLength: 0)
                    Text([rainText, windText].compactMap { $0 }.joined(separator: " · ")).font(.caption)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            small
        }
    }

    /// Küçük telefonda iki çizgiye kalan yer azdır, günlerin iki satırına daha büyük pay verilir.
    private func large(_ details: WeatherDetails) -> some View {
        GeometryReader { space in
            VStack(alignment: .leading, spacing: 4) {
                hours(details)
                Divider()
                days(details, height: max(60, (space.size.height - 121) * 0.57))
                facts(details)
            }
        }
    }

    /// Orta boyda saatlik tahmin açıkken, bir saat içinde yağış varsa soluna grafiği gelir.
    private func showsRain(_ details: WeatherDetails) -> Bool {
        family == .systemMedium && !entry.isDaily && details.isRainNear
    }

    /// Saydam ve renkli ana ekranda iOS bütün renkleri tek renge çevirir, koyu simge beyaz zeminde kaybolur.
    private var isTinted: Bool { renderingMode != .fullColor }

    private var switcher: some View {
        HStack(spacing: 0) {
            part(tr("Saatlik tahmin"), symbol: "clock", isDaily: false)
            part(tr("Günlük tahmin"), symbol: "calendar", isDaily: true)
        }
        .background(ink.opacity(0.18), in: .capsule)
    }

    private func part(_ title: String, symbol: String, isDaily: Bool) -> some View {
        let isChosen = entry.isDaily == isDaily
        return Button(intent: ShowWeatherDays(isDaily: isDaily)) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isChosen && !isTinted ? Color.black.opacity(0.75) : ink)
                .frame(width: family == .systemSmall ? 30 : 36, height: 26)
                .background { if isChosen { Capsule().fill(.white.opacity(isTinted ? 0.3 : 0.9)) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder
    private func hours(_ details: WeatherDetails) -> some View {
        let step = entry.isEveryTwoHours ? 2 : 1
        let shown = Array(details.hours.enumerated().filter { $0.offset % step == 0 }.map(\.element).prefix(showsRain(details) ? 4 : count))
        TemperatureLine(
            points: shown.map { hour in
                let chance = (hour.chance ?? 0) >= 20 ? hour.chance.map { "%\($0)" } : nil
                return TemperatureLine.Point(temperature: hour.weather.temperature, symbol: symbol(hour.weather), note: chance, color: entry.sunColor(hour.weather.isDay))
            }, noteColor: entry.background == .system ? .blue : Color(red: 0.78, green: 0.95, blue: 1), fontSize: hourSize, isColored: isColored)
        labels(shown.enumerated().map { index, hour in
            index == 0 ? tr("Şimdi") : hour.start.formatted(style(details).hour(.twoDigits(amPM: .omitted)))
        })
    }

    private var hourSize: CGFloat {
        switch family {
        case .systemLarge: 15
        case .systemSmall: 14
        default: 12
        }
    }

    /// Bir satıra sığan nokta sayısı.
    private var count: Int { family == .systemSmall ? 4 : 8 }

    /// Üstte gündüz, altta gece sıcaklıkları.
    @ViewBuilder
    private func days(_ details: WeatherDetails, height: CGFloat? = nil) -> some View {
        let shown = Array(details.days.prefix(count))
        let size: CGFloat = family == .systemLarge ? 14 : 11
        VStack(spacing: 0) {
            TemperatureLine(points: shown.map { TemperatureLine.Point(temperature: $0.high, symbol: symbol($0.weather), color: entry.sunColor(true)) }, fontSize: size, isColored: isColored)
            TemperatureLine(
                points: shown.map {
                    TemperatureLine.Point(temperature: $0.low, symbol: symbol(Weather(temperature: $0.low, code: $0.code, isDay: false)))
                }, fontSize: size, isTextBelow: true, isColored: isColored)
                .opacity(0.85)
        }
        .frame(height: height)
        labels(shown.enumerated().map { index, day in index == 0 ? tr("Bugün") : day.start.formatted(style(details).weekday(.abbreviated)) })
    }

    private func labels(_ texts: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                Text(text).fontWeight(index == 0 ? .bold : .regular).frame(maxWidth: .infinity)
            }
        }
        .font(.caption2)
        .foregroundStyle(ink.opacity(0.85))
    }

    private func style(_ details: WeatherDetails) -> Date.FormatStyle {
        Date.FormatStyle(locale: AppLanguage.locale, timeZone: details.timeZone)
    }

    private func facts(_ details: WeatherDetails) -> some View {
        let facts: [(symbol: String, text: String)] = [
            details.feelsLike.map { ("thermometer.medium", tr("Hissedilen \(Int($0.rounded()))°")) },
            windText.map { ("wind", $0) },
            details.gust.map { ("tornado", tr("Ani \(Int($0.rounded())) km/sa")) },
            details.humidity.map { ("humidity.fill", tr("Nem %\($0)")) },
            details.uv.map { ("sun.max", "UV \(Int($0.rounded()))") },
            details.airQualityLevel.map { ("aqi.medium", tr("Hava \($0.lowercased())")) },
        ].compactMap { $0 }
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
            ForEach(facts, id: \.symbol) { fact in Label(fact.text, systemImage: fact.symbol).font(.footnote) }
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private var small: some View {
        if let weather = entry.weather, let place = entry.place {
            VStack(alignment: .leading, spacing: 2) {
                placeName(place).font(.headline).minimumScaleFactor(0.7)
                Text(weather.temperatureText).font(.system(size: 44, weight: .light))
                Spacer(minLength: 0)
                if let warning {
                    Label(warning.kind.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(entry.background == .system ? Color.orange : .yellow)
                } else {
                    Image(systemName: symbol(weather)).font(.callout)
                        .symbolRenderingMode(isColored ? .multicolor : .monochrome).accessibilityHidden(true)
                }
                Text(weather.summary).font(.footnote.weight(.medium))
                if let today = entry.details?.days.first {
                    Text("Y:\(Int(today.high.rounded()))° D:\(Int(today.low.rounded()))°").font(.footnote.weight(.medium))
                        .accessibilityLabel(tr("En yüksek \(Int(today.high.rounded())), en düşük \(Int(today.low.rounded())) derece"))
                } else if let windText {
                    Text(windText).font(.footnote.weight(.medium))
                }
            }
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "cloud.sun").font(.title2)
                Text(entry.emptyText).font(.caption2)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
        }
    }
}

/// Simgeyle yazı arasında dar boşluk.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
