import MapKit
import StreamCore
import SwiftUI
import WidgetKit

// Widget'ların kaynağı burada olduğu gibi derlenir. Uygulamanın içinde widget boyu verilemediği için hazirla.sh,
// boyu ve zemini okuyan satırları aşağıdaki karşılıklarına çevirir.

enum DenemeYeri { case widget }

extension EnvironmentValues {
    @Entry var denemeBoyu: WidgetFamily = .systemSmall
    @Entry var denemeZemini = true
    @Entry var denemePayi: CGFloat = 16
}

struct DenemeZemini<Ground: View>: ViewModifier {
    @Environment(\.denemeBoyu) private var family
    @Environment(\.denemePayi) private var margin
    let ground: Ground

    private var isLock: Bool { [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) }

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity).padding(isLock ? 0 : margin).background { if !isLock { ground } }
    }
}

extension View {
    func denemeZemini<Style: ShapeStyle>(_ style: Style, for place: DenemeYeri) -> some View {
        modifier(DenemeZemini(ground: Rectangle().fill(style)))
    }

    func denemeZemini<Ground: View>(for place: DenemeYeri, @ViewBuilder content: () -> Ground) -> some View {
        modifier(DenemeZemini(ground: ZStack { content() }))
    }
}

struct Olcu {
    let name: String
    let small: CGSize, medium: CGSize, large: CGSize, circle: CGSize, rectangle: CGSize, line: CGSize

    init(_ name: String, _ sides: [CGFloat]) {
        self.name = name
        small = CGSize(width: sides[0], height: sides[0])
        medium = CGSize(width: sides[1], height: sides[0])
        large = CGSize(width: sides[1], height: sides[2])
        circle = CGSize(width: sides[3], height: sides[3])
        rectangle = CGSize(width: sides[4], height: sides[3])
        line = CGSize(width: sides[5], height: 26)
    }

    /// Apple'ın tasarım rehberindeki iPhone ölçüleri.
    static let all = [
        Olcu("promax", [170, 364, 382, 76, 172, 257]), Olcu("plus-xr", [169, 360, 379, 76, 160, 248]),
        Olcu("iphone17", [158, 338, 354, 72, 160, 234]), Olcu("mini", [155, 329, 345, 72, 157, 225]),
        Olcu("se", [148, 321, 324, 68, 153, 225]),
    ]

    func size(_ family: WidgetFamily) -> CGSize {
        switch family {
        case .systemMedium: medium
        case .systemLarge: large
        case .accessoryCircular: circle
        case .accessoryRectangular: rectangle
        case .accessoryInline: line
        default: small
        }
    }
}

struct Kart: Identifiable {
    let id = UUID()
    let name: String
    let families: [WidgetFamily]
    var margin: CGFloat = 16
    let view: () -> AnyView

    init<Content: View>(_ name: String, _ families: [WidgetFamily], margin: CGFloat = 16, @ViewBuilder view: @escaping () -> Content) {
        self.name = name
        self.families = families
        self.margin = margin
        self.view = { AnyView(view()) }
    }
}

@MainActor
enum Kartlar {
    static let home: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    static let lock: [WidgetFamily] = [.accessoryRectangular, .accessoryInline]

    static func picture(_ size: CGSize, _ hue: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { space in
            UIColor(hue: hue, saturation: 0.6, brightness: 0.6, alpha: 1).setFill()
            space.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.3, brightness: 0.9, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: size.width * 0.2, y: size.height * 0.2, width: size.width * 0.6, height: size.width * 0.6)).fill()
        }
    }

    static func weather(storm: Bool = false, rain: Bool = false, _ change: (inout WeatherEntry) -> Void = { _ in }) -> WeatherEntry {
        var entry = WeatherEntry(date: Ornek.now, place: "Kahramanmaraş", isHere: true)
        entry.weather = Weather(temperature: -12, code: 2, isDay: true, wind: 48)
        entry.details = Ornek.details(storm: storm, rain: rain)
        entry.rain = Ornek.rain(in: 106)
        entry.sun = SunPhase(latitude: 39.9, longitude: 32.8, at: Ornek.now)
        entry.background = .dynamic
        change(&entry)
        return entry
    }

    static func films(_ title: String, _ count: Int, wide: Bool = false, pictures: Bool = true) -> FilmEntry {
        var entry = FilmEntry(date: Ornek.now, title: title, isWide: wide)
        let size = wide ? CGSize(width: 320, height: 180) : CGSize(width: 200, height: 300)
        for index in 0..<count {
            let data: Data? = pictures ? picture(size, CGFloat(index) / 8).jpegData(compressionQuality: 0.7) : nil
            let name = "Yüzüklerin Efendisi: Kralın Dönüşü \(index)"
            let source: String? = wide ? nil : "Örnek Hesap Adı"
            let link = URL(string: "olcstream://film/\(index)")
            entry.films.append(WidgetFeed.Title(id: "\(index)", name: name, source: source, link: link, progress: index == 1 ? 0.4 : nil, picture: data))
        }
        return entry
    }

    static func radio(_ change: (inout RadioEntry) -> Void) -> RadioEntry {
        var entry = RadioEntry(date: Ornek.now, station: Ornek.station)
        change(&entry)
        return entry
    }

    static func calendar() -> CalendarEntry {
        var entry = CalendarEntry(date: Ornek.now)
        let titles = ["Diş hekimi randevusu, Kızılay", "Proje değerlendirme toplantısı", "Ayşe'nin doğum günü", "Araç muayenesi son gün"]
        for day in 0..<5 {
            let start = Ornek.now.addingTimeInterval(Double(day) * 86_400)
            var items: [CalendarEntry.Item] = []
            for index in 0..<2 {
                let color: Color = index == 0 ? .red : .blue
                items.append(
                    CalendarEntry.Item(
                        id: day * 2 + index, title: titles[(day + index) % 4], color: color, start: start.addingTimeInterval(7200), isAllDay: index == 1))
            }
            entry.days.append(CalendarEntry.Day(date: start.addingTimeInterval(-16 * 3600), items: items))
        }
        return entry
    }

    static func forecast(_ change: @escaping (inout WeatherEntry) -> Void) -> some View {
        let entry = weather { change(&$0) }
        return WeatherWidgetView(entry: entry).modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
    }

    static func rain(_ start: Int?, wet: Bool = false) -> some View {
        let entry = weather {
            $0.rain = start.flatMap { Ornek.rain(in: $0) } ?? Ornek.rain(in: 900)
            if wet { $0.wetUntil = Ornek.now.addingTimeInterval(3600) }
        }
        return RainWidgetView(entry: entry).modifier(WeatherSky(weather: entry.weather, sun: entry.sun, background: entry.background))
    }

    static func team(_ next: SportsMatch?, _ last: SportsMatch?) -> some View {
        let entry = TeamEntry(date: Ornek.now, team: next == nil && last == nil ? nil : Ornek.team, next: next, last: last)
        return TeamWidgetView(entry: entry).denemeZemini(for: .widget) { TeamWidgetView.background(entry) }
    }

    static func player(_ change: (inout RadioEntry) -> Void) -> some View {
        let entry = radio(change)
        return RadioWidgetView(entry: entry).denemeZemini(for: .widget) { RadioBackground(entry: entry) }
    }

    static func shelf(_ entry: FilmEntry) -> some View { FilmsView(entry: entry).denemeZemini(Color(.secondarySystemBackground), for: .widget) }

    static var all: [Kart] { weatherCards + skyCards + lockCards + titleCards + otherCards }

    static var weatherCards: [Kart] {
        let plain = weather()
        let alarm = weather(storm: true)
        return [
            Kart("hava", home + [.accessoryCircular]) { forecast { _ in } },
            Kart("hava ılık", home) { forecast { $0.details = Ornek.mild(); $0.weather = Weather(temperature: 15, code: 2, isDay: true) } },
            Kart("tahmin saatlik", [.systemSmall, .systemMedium]) { forecast { $0.small = .forecast } },
            Kart("tahmin günlük", [.systemSmall, .systemMedium]) { forecast { $0.small = .forecast; $0.isDaily = true } },
            Kart("tahmin yağış", [.systemSmall, .systemMedium]) { forecast { $0.small = .forecast; $0.details = Ornek.details(storm: false, rain: true) } },
            Kart("hava yok", home) { forecast { $0.weather = nil; $0.details = nil } },
            Kart("havaGenel", [.systemMedium, .systemLarge]) { SkyFrame(entry: plain) { WeatherOverview(entry: plain, weather: $0) } },
            Kart("havaAyrinti", [.systemSmall]) { SkyFrame(entry: plain) { WeatherFacts(entry: plain, weather: $0) } },
            Kart("havaGunler", [.systemSmall]) { SkyFrame(entry: plain) { DayList(entry: plain, weather: $0) } },
            Kart("havaSimdi", [.systemSmall, .systemMedium]) { SkyFrame(entry: alarm, needsDetails: false) { CurrentWeather(entry: alarm, weather: $0) } },
            Kart("havaSaatlik", [.systemSmall, .systemMedium]) { SkyFrame(entry: plain) { _ in HourLine(entry: plain) } },
            Kart("havaGunluk", [.systemSmall, .systemMedium]) {
                SkyFrame(entry: plain) { _ in
                    VStack(spacing: 4) {
                        SkyHeader(entry: plain)
                        DayLines(entry: plain)
                    }
                }
            },
            Kart("saat ayrıntı uv", home) { SkyFrame(entry: plain) { _ in HourLine(entry: plain, extra: .uv) } },
            Kart("saat ayrıntı yağış", home) { SkyFrame(entry: plain) { _ in HourLine(entry: plain, extra: .rain) } },
            Kart("saat ayrıntı rüzgâr", home) { SkyFrame(entry: plain) { _ in HourLine(entry: plain, extra: .wind) } },
        ]
    }

    static var skyCards: [Kart] {
        let spot = SkySpot(name: "Kahramanmaraş", spot: .init(latitude: 37.6, longitude: 36.9), timeZone: Ornek.zone)
        let map = picture(CGSize(width: 400, height: 400), 0.6)
        return [
            Kart("yagmur 4 gün", [.systemSmall, .accessoryRectangular, .accessoryInline]) { rain(106) },
            Kart("yagmur 6 gün", [.systemSmall, .accessoryRectangular, .accessoryInline]) { rain(155) },
            Kart("yagmur sürüyor", [.systemSmall, .accessoryRectangular, .accessoryInline]) { rain(-1) },
            Kart("yagmur şimdi", [.systemSmall, .accessoryRectangular, .accessoryInline]) { rain(nil, wet: true) },
            Kart("yagmur yok", [.systemSmall, .accessoryRectangular, .accessoryInline]) { rain(nil) },
            Kart("radar", home, margin: 0) { RadarWidgetView(entry: RadarEntry(date: Ornek.now, picture: map, time: Ornek.now)) },
            Kart("firtina", home, margin: 0) { StormWidgetView(entry: StormEntry(date: Ornek.now, storm: Ornek.storm, others: 3, picture: map)) },
            Kart("gelgit", home) { TideWidgetView(entry: TideEntry(date: Ornek.now, place: spot, tide: Ornek.tide)) },
            Kart("gunes", [.systemSmall]) { SunWidgetView(entry: SkySpotEntry(date: Ornek.now, place: spot)) },
            Kart("ay", home) {
                MoonWidgetView(entry: SkySpotEntry(date: Ornek.now, place: spot)).denemeZemini(.black, for: .widget).environment(\.colorScheme, .dark)
            },
        ]
    }

    static var lockCards: [Kart] {
        let facts = LockWeather.allCases.map { choice in
            Kart("kilit \(choice.rawValue)", lock + [.accessoryCircular]) { forecast { $0.lock = choice } }
        }
        return facts + [
            Kart("kilit sisli", lock) { forecast { $0.lock = .sky; $0.weather = Weather(temperature: -12, code: 96, isDay: true) } },
            Kart("kilit saatlik", [.accessoryRectangular]) { forecast { $0.lockForecast = .hourly } },
            Kart("kilit günlük", [.accessoryRectangular]) { forecast { $0.lockForecast = .daily } },
            Kart("kilit hava yok", lock + [.accessoryCircular]) { forecast { $0.weather = nil; $0.details = nil; $0.place = nil } },
        ]
    }

    static var titleCards: [Kart] {
        [
            Kart("sonFilmler", [.systemSmall]) { shelf(films("Son eklenen filmler · Bilim kurgu", 1)) },
            Kart("sonFilmler", [.systemMedium]) { shelf(films("Son eklenen filmler · Bilim kurgu", 4)) },
            Kart("sonFilmler", [.systemLarge]) { shelf(films("Son eklenen filmler · Bilim kurgu", 8)) },
            Kart("yeniFilmler", [.systemSmall]) { shelf(films("Yeni çıkan filmler", 1, wide: true)) },
            Kart("yeniFilmler", [.systemMedium]) { shelf(films("Yeni çıkan filmler", 2, wide: true)) },
            Kart("yeniFilmler", [.systemLarge]) { shelf(films("Yeni çıkan filmler", 6, wide: true)) },
            Kart("sonFilmler kilit", lock) { shelf(films("Son eklenen filmler · Bilim kurgu", 1)) },
            Kart("boş raf", home + lock) { shelf(FilmEntry(date: Ornek.now, title: "İzlemeye devam et", emptyText: "Uygulamayı bir kez aç")) },
        ]
    }

    /// Widget'ta seçilebilen bütün radyo listelerinin adları.
    static var radioLists: [Kart] {
        var lists = [RadioTour.favorites, RadioTour.account, RadioTour.allWorld, RadioTour.world, RadioTour.turkey]
        for mix in TurkishMix.allCases { lists.append(RadioTour.list(of: mix)) }
        for genre in RadioGenre.allCases { lists.append(genre.rawValue) }
        for code in ["GB", "BA", "AE", "CD"] { lists.append(RadioTour.list(ofCountry: code)) }
        return lists.map { list in
            let tour = RadioTour(list: list, isShuffled: true, seconds: 60, stays: false)
            return Kart("tür \(list)", [.systemSmall, .accessoryRectangular]) { player { $0.station = nil; $0.tour = tour } }
        }
    }

    static var otherCards: [Kart] {
        let cover = picture(CGSize(width: 300, height: 300), 0.1).jpegData(compressionQuality: 0.8)
        let tour = RadioTour(list: RadioTour.allTurkey, isShuffled: true, seconds: 60, stays: false)
        return [
            Kart("radyo çalıyor", home + lock) {
                player {
                    $0.song = "Kara Sevda Çekenlerin Bitmeyen Türküsü"
                    $0.artist = "Neşet Ertaş ve Saz Arkadaşları"
                    $0.isOn = true
                    $0.isMoving = true
                    $0.picture = cover
                }
            },
            Kart("radyo duruyor", home + lock) { player { _ in } },
            Kart("radyo liste", home + lock) { player { $0.station = nil; $0.tour = tour } },
            Kart("radyo liste çalıyor", home + lock) { player { $0.tour = tour; $0.list = tour.list; $0.isOn = true; $0.isMoving = true } },
            Kart("radyo yok", home + lock) { player { $0.station = nil; $0.emptyText = "Uygulamada bir radyo aç" } },
            Kart("takvim", home + lock) { CalendarWidgetView(entry: calendar()).denemeZemini(Color(.secondarySystemBackground), for: .widget) },
            Kart("takvim izin", home + lock) {
                CalendarWidgetView(entry: CalendarEntry(date: Ornek.now, isAllowed: false)).denemeZemini(Color(.secondarySystemBackground), for: .widget)
            },
            Kart("kisayollar", home) { ShortcutsView().denemeZemini(Color(.secondarySystemBackground), for: .widget) },
            Kart("mac", [.systemSmall, .systemMedium] + lock) { team(Ornek.match(), Ornek.match(finished: true)) },
            Kart("mac sonuç", [.systemSmall, .systemMedium] + lock) { team(nil, Ornek.match(finished: true)) },
            Kart("mac boş", [.systemSmall, .systemMedium] + lock) { team(nil, nil) },
        ] + radioLists + ShortcutPage.allCases.map { page in
            Kart("düğme \(page.rawValue)", [.accessoryCircular]) { ShortcutButtonView(page: page).denemeZemini(.clear, for: .widget) }
        }
    }
}

struct Pano: View {
    let cards: [Kart]
    let family: WidgetFamily
    let size: CGSize
    let columns: Int

    private var isLock: Bool { [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(stride(from: 0, to: cards.count, by: columns)), id: \.self) { start in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(cards[start..<min(start + columns, cards.count)]) { card in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.name).font(.system(size: 9)).foregroundStyle(.yellow).lineLimit(1)
                            cell(card)
                        }
                        .frame(width: size.width, alignment: .leading)
                    }
                }
            }
        }
        .padding(10)
        .background(Color(white: 0.25))
    }

    @ViewBuilder
    private func cell(_ card: Kart) -> some View {
        let view = card.view()
            .environment(\.denemeBoyu, family)
            .environment(\.denemePayi, card.margin)
            .frame(width: size.width, height: size.height)
        if isLock {
            // Saatin üstündeki satırın yazı boyu bir ekran görüntüsünden ölçüldü.
            view.font(family == .accessoryInline ? .system(size: 18, weight: .medium) : .body)
                .lineLimit(family == .accessoryInline ? 1 : nil)
                .environment(\.colorScheme, .dark).foregroundStyle(.white).border(.red.opacity(0.6), width: 0.5)
        } else {
            view.containerShape(.rect(cornerRadius: 24)).clipShape(.rect(cornerRadius: 24))
        }
    }
}

@main
struct DenemeApp: App {
    var body: some Scene { WindowGroup { Color.gray.task { await draw() } } }

    @MainActor
    private func draw() async {
        let folder = URL.documentsDirectory
        let families: [(WidgetFamily, String, Int)] = [
            (.systemSmall, "kucuk", 8), (.systemMedium, "orta", 4), (.systemLarge, "buyuk", 4),
            (.accessoryRectangular, "kilit-dikdortgen", 6), (.accessoryInline, "kilit-satir", 5), (.accessoryCircular, "kilit-yuvarlak", 10),
        ]
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        for size in Olcu.all {
            for (family, name, columns) in families {
                let all = Kartlar.all.filter { $0.families.contains(family) }
                // Çok uzun sayfa boş çizilir, bu yüzden bölünür.
                for start in stride(from: 0, to: all.count, by: 48) {
                let cards = Array(all[start..<min(start + 48, all.count)])
                let part = start == 0 ? "" : "-\(start / 48 + 1)"
                let host = UIHostingController(rootView: Pano(cards: cards, family: family, size: size.size(family), columns: columns).ignoresSafeArea())
                host.overrideUserInterfaceStyle = size.name == "promax" ? .light : .dark
                let fit = host.sizeThatFits(in: CGSize(width: 4000, height: 8000))
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: fit)
                window.rootViewController = host
                window.isHidden = false
                window.layoutIfNeeded()
                try? await Task.sleep(for: .seconds(1))
                let format = UIGraphicsImageRendererFormat()
                format.scale = 2
                let image = UIGraphicsImageRenderer(size: fit, format: format).image { _ in
                    _ = host.view.drawHierarchy(in: CGRect(origin: .zero, size: fit), afterScreenUpdates: true)
                }
                try? image.pngData()?.write(to: folder.appending(path: "\(size.name)-\(name)\(part).png"))
                window.isHidden = true
                }
            }
        }
        try? Data().write(to: folder.appending(path: "bitti"))
    }
}
