import StreamCore
import SwiftUI

/// Sayfalardaki hava ve saat satırının yeri.
enum PageWeatherSpot: String, CaseIterable, Identifiable {
    case aboveBar, top, bottom, hidden

    static let storageKey = "havaSayfaYeri"
    /// Sayfalarda kapalı gelir, isteyen Ayarlar'dan ekler.
    static let atFirst = hidden

    var id: Self { self }

    var name: String {
        switch self {
        case .aboveBar: "En üstte"
        case .top: "Üst düğmelerin altında"
        case .bottom: "En altta"
        case .hidden: "Kapalı"
        }
    }
}

/// İzlerken hava ve saatin görüntüdeki yeri.
enum PlayerWeatherSpot: String, CaseIterable, Identifiable {
    case automatic, topLeading, top, topTrailing, bottomLeading, bottom, bottomTrailing, hidden

    static let storageKey = "havaYayinYeri"

    var id: Self { self }

    var name: String {
        switch self {
        case .automatic: "Kendiliğinden"
        case .topLeading: "Sol üst"
        case .top: "Üst orta"
        case .topTrailing: "Sağ üst"
        case .bottomLeading: "Sol alt"
        case .bottom: "Alt orta"
        case .bottomTrailing: "Sağ alt"
        case .hidden: "Kapalı"
        }
    }

    var alignment: Alignment? {
        switch self {
        case .automatic, .hidden: nil
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }
}

/// Görüntünün üstünde, seçilen köşede duran saat ve hava.
struct PlacedClockWeather: View {
    /// Yer seçilmediyse kullanılır.
    let usual: Alignment
    /// Düğmeler görünürken seçilen köşe dolu olabilir, o zaman hep alışılmış yerinde durur.
    var isUsualOnly = false
    /// Alttaki ilerleme çubuğuna binmesin.
    var bottomSpace: CGFloat = 10
    var sideSpace: CGFloat = 12
    @AppStorage(PlayerWeatherSpot.storageKey) private var spot = PlayerWeatherSpot.automatic

    var body: some View {
        let alignment = isUsualOnly ? usual : spot.alignment ?? usual
        ClockWeatherBadge()
            .padding(.top, 10)
            .padding(.bottom, alignment.vertical == .bottom ? bottomSpace : 10)
            .padding(.horizontal, sideSpace)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .allowsHitTesting(false)
    }
}

/// Yayının köşesindeki saat ve hava. İkisi ayrı ayrı kapatılabilir.
struct ClockWeatherBadge: View {
    /// Verilirse dokununca çağrılır.
    var action: (() -> Void)?
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.dateKey) private var showsDate = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true
    @AppStorage(PlayerWeatherSpot.storageKey) private var spot = PlayerWeatherSpot.automatic
    @AppStorage(WeatherModel.feelsKey) private var feels = false

    var body: some View {
        // Düğmelerin yanında yer kalmazsa tarih yazılmaz, satır bölünmez.
        ViewThatFits(in: .horizontal) {
            row(showsDate: showsDate)
            row(showsDate: false)
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 3)
        .opens(.weather, pick)
        .allowsHitTesting(action != nil)
        .refreshesWeather(showsWeather)
    }

    private var pick: ((QuickSetting) -> Void)? {
        guard let action else { return nil }
        return { _ in action() }
    }

    private func row(showsDate: Bool) -> some View {
        HStack(spacing: 8) {
            if spot != .hidden, showsWeather, let weather = model.weather {
                let temperature = model.temperatureText(feels: feels) ?? weather.temperatureText
                Label(temperature, systemImage: weather.symbol)
                    .accessibilityLabel("Hava: \(temperature), \(weather.summary)")
            }
            if spot != .hidden { DateClock(showsDate: showsDate, showsClock: showsClock) }
        }
        .lineLimit(1)
    }
}

extension EnvironmentValues {
    /// Sayfanın düğmelerinin üstünde, bütün sekmeler için ortak hava satırı duruyor mu.
    @Entry var hasSharedWeatherRow = false
}

extension View {
    /// Hava satırını sayfaların kendi düğmelerinin de üstüne koyar. Oynatıcıda ve yan çevrilince yer kaplamaz.
    func weatherAboveBars() -> some View {
        modifier(WeatherAboveBars())
    }

    /// Sekmelerin en üstünde (arama alanının da üstünde) veya en altında duran hava ve saat.
    func weatherOnTop() -> some View {
        safeAreaInset(edge: .top, spacing: 0) { ClockWeatherRow(edge: .top) }
            .safeAreaInset(edge: .bottom, spacing: 0) { ClockWeatherRow(edge: .bottom) }
    }

    /// Büyük sayfa adı hava satırının altında durur, sistemin başlığı hep en üstte kalırdı.
    func weatherOnTop(above title: String, hidesTitle: Bool = false, isHidden: Bool = false) -> some View {
        modifier(WeatherAndTitle(title: title, hidesTitle: hidesTitle, isHidden: isHidden))
    }
}

/// Sayfa açılırken ekranın boyu değişirse iPhone başlığı eski yerinde, saatin ve şebekenin üstünde bırakabilir.
@MainActor
private enum NavigationBarRepair {
    static func run() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.safeAreaInsets.top > 0 {
                window.rootViewController.map { visit($0, in: window) }
            }
        }
    }

    private static func visit(_ controller: UIViewController, in window: UIWindow) {
        if let navigation = controller as? UINavigationController { repair(navigation, in: window) }
        controller.children.forEach { visit($0, in: window) }
        controller.presentedViewController.map { visit($0, in: window) }
    }

    private static func repair(_ navigation: UINavigationController, in window: UIWindow) {
        let bar = navigation.navigationBar
        guard navigation.view.window === window, !navigation.isNavigationBarHidden, navigation.transitionCoordinator == nil,
            bar.convert(bar.bounds, to: window).minY < window.safeAreaInsets.top - 8
        else { return }
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.setNavigationBarHidden(false, animated: false)
    }
}

private struct WeatherAboveBars: ViewModifier {
    @State private var screen = ScreenShape.shared
    @AppStorage(PageWeatherSpot.storageKey) private var spot = PageWeatherSpot.atFirst
    @State private var presence = PlayerPresence.shared

    func body(content: Content) -> some View {
        let isShown = spot == .aboveBar && !presence.hidesWeatherRow && !screen.isFull
        VStack(spacing: 0) {
            if isShown { ClockWeatherRow(edge: nil) }
            content.environment(\.hasSharedWeatherRow, isShown)
        }
        .background { Color(.systemBackground).ignoresSafeArea() }
        .task(id: isShown) {
            // Satır, sayfa açılırken kalkıp gelir. Geçiş bitince başlığın yeri denetlenir.
            guard (try? await Task.sleep(for: .seconds(0.8))) != nil else { return }
            NavigationBarRepair.run()
        }
    }
}

private struct WeatherAndTitle: ViewModifier {
    let title: String
    let hidesTitle: Bool
    let isHidden: Bool
    /// Kaydırınca ad kapanır, listeye yer açılır.
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        scrolling(content)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    if !isHidden { ClockWeatherRow(edge: .top) }
                    if !isScrolled, !hidesTitle {
                        Text(title)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, 20)
                            .padding(.top, 4)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !isHidden { ClockWeatherRow(edge: .bottom) } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // Ad iki kez yazmasın.
            .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) } }
    }

    @ViewBuilder
    private func scrolling(_ content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                // Ad kapanınca kaydırma payı da değişir, iki sınır arasındaki boşluk gidip gelmeyi önler.
                if offset > 90, !isScrolled {
                    withAnimation(.snappy) { isScrolled = true }
                } else if offset < 8, isScrolled {
                    withAnimation(.snappy) { isScrolled = false }
                }
            }
        } else {
            content
        }
    }
}

/// Sekmelerdeki şehir, hava ve saat satırı. Seçilen yer bu kenar değilse yer kaplamaz.
struct ClockWeatherRow: View {
    /// Sayfanın içindeki kenar. Bütün sekmelerin üstündeki ortak satırda boştur.
    let edge: VerticalEdge?
    @Environment(\.hasSharedWeatherRow) private var hasSharedRow
    @AppStorage(PageWeatherSpot.storageKey) private var spot = PageWeatherSpot.atFirst
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.dateKey) private var showsDate = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true

    @AppStorage(WeatherModel.feelsKey) private var feels = false
    @AppStorage(WeatherModel.hidesWarningsKey) private var hidesWarnings = false

    private var weather: Weather? { showsWeather ? model.weather : nil }

    private var isHere: Bool {
        switch edge {
        case nil: true
        // Ortak satırın olmadığı pencerelerde ve oynatıcı sayfalarında satır sayfanın içinde durur.
        case .top: spot == .top || (spot == .aboveBar && !hasSharedRow)
        case .bottom: spot == .bottom
        }
    }

    var body: some View {
        Group {
            if isHere, weather != nil || showsClock || showsDate {
                HStack {
                    if let weather {
                        Label {
                            Text([model.city, model.temperatureText(feels: feels), weather.summary].compactMap { $0 }.joined(separator: " · "))
                        } icon: {
                            Image(systemName: weather.symbol)
                        }
                        if let chance = model.rainChance {
                            Label("%\(chance)", systemImage: "umbrella.fill")
                                .foregroundStyle(.secondary)
                                .fixedSize()
                                .accessibilityLabel("Yağış olasılığı yüzde \(chance)")
                        }
                    }
                    if showsWeather, !hidesWarnings, let warning = model.details?.warnings.first {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Uyarı: \(warning.kind.title)")
                    }
                    Spacer()
                    DateClock(showsDate: showsDate, showsClock: showsClock).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .glass(in: .capsule)
                .contentShape(.capsule)
                .onTapGesture { if showsWeather { AppLinks.shared.open(.weather) } }
                .accessibilityAddTraits(showsWeather ? .isButton : [])
                .accessibilityHint(showsWeather ? "Hava sayfasını açar" : "")
                .contextMenu {
                    Group {
                        Toggle("Saat", isOn: $showsClock)
                        Toggle("Tarih", isOn: $showsDate)
                        Toggle("Hava durumu", isOn: $showsWeather)
                    }
                    .toggleStyle(.automatic)
                    Picker("Yeri", selection: $spot) {
                        ForEach(PageWeatherSpot.allCases) { Text($0.name).tag($0) }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            } else {
                // Hava isteği bağlanacak bir görünüm ister.
                Color.clear.frame(height: 0)
            }
        }
        .refreshesWeather(showsWeather)
    }
}

struct ClockWeatherSettings: View {
    /// Hava sayfasında saat ve tarih anahtarları yer almaz.
    var showsClockRows = true
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.dateKey) private var showsDate = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true
    @AppStorage(WeatherModel.providerKey) private var provider = ""
    @AppStorage(WeatherModel.openWeatherKey) private var openWeatherKey = ""
    @AppStorage(WeatherModel.forecaKey) private var forecaKey = ""
    @AppStorage(WeatherModel.weatherAPIKey) private var weatherAPIKey = ""
    @AppStorage(WeatherModel.pirateKey) private var pirateKey = ""
    @AppStorage(WeatherModel.tomorrowKey) private var tomorrowKey = ""
    @AppStorage(WeatherModel.visualCrossingKey) private var visualCrossingKey = ""
    @AppStorage(PageWeatherSpot.storageKey) private var pageSpot = PageWeatherSpot.atFirst
    @AppStorage(PlayerWeatherSpot.storageKey) private var playerSpot = PlayerWeatherSpot.automatic
    @State private var placeText = ""
    @State private var isSearching = false
    @State private var placeNotFound = false
    @State private var showsPage = false

    var body: some View {
        Section {
            if showsClockRows {
                // Sayfalardaki satır kapalıyken de hava sayfasına buradan girilir.
                Button("Hava durumu sayfasını aç", systemImage: "cloud.sun") { showsPage = true }
                    .fullScreenCover(isPresented: $showsPage) { WeatherView() }
                Toggle("Saati göster", isOn: $showsClock)
                Toggle("Tarihi göster", isOn: $showsDate)
            }
            Toggle("Hava durumunu göster", isOn: $showsWeather)
            Picker("Sayfalardaki yeri", selection: $pageSpot) {
                ForEach(PageWeatherSpot.allCases) { Text($0.name).tag($0) }
            }
            Picker("İzlerken yeri", selection: $playerSpot) {
                ForEach(PlayerWeatherSpot.allCases) { Text($0.name).tag($0) }
            }
            if showsWeather {
                Picker("Hava kaynağı", selection: $provider) {
                    Text("Dinamik").tag("")
                    ForEach(WeatherProvider.allCases) { Text($0.name).tag($0.rawValue) }
                }
                keyField(.openWeather, text: $openWeatherKey)
                keyField(.foreca, text: $forecaKey)
                keyField(.weatherAPI, text: $weatherAPIKey)
                keyField(.pirateWeather, text: $pirateKey)
                keyField(.tomorrow, text: $tomorrowKey)
                keyField(.visualCrossing, text: $visualCrossingKey)
                if !model.providers.isEmpty {
                    LabeledContent("Şu an gösterilen", value: WeatherProvider.names(model.providers))
                }
                if let station = model.station {
                    LabeledContent("Ölçüm istasyonu", value: "\(station.name) · \(station.distance) km")
                }
            }
            if showsWeather { place }
        } footer: {
            Text("Sayfalardaki satıra basılı tutunca da açılıp kapanır ve yeri değişir. İzlerken düğmeler görününce yazı onlara yer açar. YouTube yayınlarında görüntünün üstüne konmaz. Dinamik, bütün kaynakların ortalamasını alır ve 80 kilometreden yakın havalimanı varsa oradaki gerçek ölçümle düzeltir. Widget'lar anahtar istemeyen iki kaynağın ortalamasını gösterir. OpenWeather, Foreca, WeatherAPI, Pirate Weather, Tomorrow.io ve Visual Crossing için openweathermap.org, developer.foreca.com, weatherapi.com, pirateweather.net, tomorrow.io ve visualcrossing.com'dan ücretsiz anahtar alınır. Yerini elle eklersen konum izni gerekmez. Konumun yaklaşık iki kilometreye yuvarlanıp sorulan kaynağa gönderilir, şehir adını Apple bulur.")
        }
        .onChange(of: provider) { model.reload() }
    }

    /// Kutu doluyken içindeki yazı görünmez, bu yüzden sitenin adı hep üstünde durur.
    private func keyField(_ source: WeatherProvider, text: Binding<String>) -> some View {
        let isFilled = !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isWorking = isFilled && model.providers.contains(source)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(source.name)
                Spacer()
                if isFilled {
                    Label(isWorking ? "Çalışıyor" : "Girildi", systemImage: isWorking ? "checkmark.circle.fill" : "key.fill")
                        .font(.caption)
                        .foregroundStyle(isWorking ? Color.green : Color.secondary)
                } else {
                    Text("İsteğe bağlı").font(.caption).foregroundStyle(.secondary)
                }
            }
            SecureField("Anahtarı buraya yapıştır", text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("\(source.name) anahtarı")
                .onSubmit { model.reload() }
                .onChange(of: text.wrappedValue) { old, new in
                    // Yapıştırınca klavyede onay beklenmez, harf harf yazarken sorulmaz.
                    if new.isEmpty || new.count - old.count > 5 { model.reload() }
                }
        }
    }

    @ViewBuilder
    private var place: some View {
        LabeledContent("Konum", value: model.place?.name ?? model.city ?? "Mevcut konum")
        if model.place == nil, model.isDenied {
            Link("Konum iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
        } else {
            Button { model.useCurrentLocation() } label: {
                HStack {
                    Label("Mevcut konumu kullan", systemImage: "location")
                    Spacer()
                    if model.place == nil { Image(systemName: "checkmark").accessibilityLabel("Seçili") }
                }
            }
        }
        HStack {
            TextField("İl veya ilçe yaz", text: $placeText)
                .autocorrectionDisabled()
                .onSubmit(search)
            if isSearching {
                ProgressView()
            } else {
                Button("Ekle", action: search).disabled(placeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        if placeNotFound {
            Text("Bu yer bulunamadı. İlle birlikte yazmayı dene, örneğin: Kadıköy, İstanbul.")
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func search() {
        let text = placeText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !isSearching else { return }
        isSearching = true
        placeNotFound = false
        Task {
            let isFound = await model.choosePlace(text)
            placeNotFound = !isFound
            if isFound { placeText = "" }
            isSearching = false
        }
    }
}

private struct DateClock: View {
    let showsDate: Bool
    let showsClock: Bool

    var body: some View {
        if showsDate || showsClock {
            TimelineView(.everyMinute) { context in
                HStack(spacing: 8) {
                    if showsDate { Text(context.date, format: .dateTime.day().month(.abbreviated).weekday(.abbreviated)) }
                    if showsClock { Text(context.date, format: .dateTime.hour().minute()) }
                }
            }
        }
    }
}

private struct WeatherRefresh: ViewModifier {
    @Environment(WeatherModel.self) private var model
    let isOn: Bool

    func body(content: Content) -> some View {
        content.task(id: isOn) {
            guard isOn else { return }
            while !Task.isCancelled {
                model.refresh()
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }
}

extension View {
    fileprivate func refreshesWeather(_ isOn: Bool) -> some View {
        modifier(WeatherRefresh(isOn: isOn))
    }
}
