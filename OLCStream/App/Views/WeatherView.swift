import StreamCore
import SwiftUI

/// Saatlik tahminin altındaki ek satır.
enum HourExtra: String, CaseIterable, Identifiable {
    case wind = "ruzgar"
    case gust = "hamle"
    case uv
    case air = "havaKalitesi"
    case none = "yok"

    var id: Self { self }

    var name: String {
        switch self {
        case .wind: "Rüzgâr"
        case .gust: "Ani rüzgâr"
        case .uv: "UV"
        case .air: "Hava kalitesi"
        case .none: "Yok"
        }
    }

    var unit: String? {
        switch self {
        case .wind: "Rüzgâr, km/sa"
        case .gust: "Ani rüzgâr, km/sa"
        case .uv: "UV"
        case .air: "Hava kalitesi, düşük olan iyidir"
        case .none: nil
        }
    }

    func text(_ hour: WeatherDetails.Hour) -> String {
        let value: Double? =
            switch self {
            case .wind: hour.weather.wind
            case .gust: hour.gust
            case .uv: hour.uv
            case .air: hour.airQuality.map(Double.init)
            case .none: nil
            }
        return value.map { "\(Int($0.rounded()))" } ?? "–"
    }
}

/// Üstteki hava satırına dokununca açılan sayfa: şimdiki hava, uyarılar, saatlik ve on günlük tahmin, radar.
struct WeatherView: View {
    @Environment(WeatherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WeatherModel.feelsKey) private var feels = false
    @AppStorage(WeatherModel.hourExtraKey) private var extra = HourExtra.wind
    @AppStorage(WeatherModel.hidesWarningsKey) private var hidesWarnings = false
    @State private var links = AppLinks.shared
    @State private var showsRadar = false
    @State private var showsClimate = false
    @State private var showsSettings = false
    @State private var shared: UIImage?
    @Environment(\.colorScheme) private var colorScheme
    /// Beyaz bulut açık zeminde görünmez, renkli simgeler yalnızca koyu görünümdedir.
    private var isColored: Bool { colorScheme == .dark }

    var body: some View {
        NavigationStack {
            List {
                if let weather = model.weather {
                    Section {
                        header(weather)
                            .listRowBackground(SkyPicture(weather: weather, spot: model.spot))
                            .listRowInsets(EdgeInsets())
                    }
                } else {
                    noWeather
                }
                if let details = model.details {
                    if !hidesWarnings { warnings(details) }
                    if details.isRainNear { rain(details) }
                    hours(details)
                }
                if let details = model.details {
                    days(details)
                    facts(details)
                }
                pages
            }
            .navigationTitle("Hava")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Radar tek dokunuşla açılır.
                if model.spot != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Radar", systemImage: "globe.europe.africa.fill") { showsRadar = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let shared {
                        ShareLink(
                            item: Image(uiImage: shared), preview: SharePreview("Hava durumu", image: Image(uiImage: shared))
                        ) { Label("Paylaş", systemImage: "square.and.arrow.up") }
                    }
                }
                if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                ToolbarItem(placement: .topBarTrailing) { Button("Kapat", systemImage: "xmark") { dismiss() } }
            }
            .task(id: model.details) { shared = shareImage() }
            .navigationDestination(isPresented: $showsRadar) {
                if let spot = model.spot { RadarView(latitude: spot.latitude, longitude: spot.longitude) }
            }
            .navigationDestination(isPresented: $showsSettings) { WeatherSettingsView() }
            .sheet(isPresented: $showsClimate) {
                if let spot = model.spot {
                    NavigationStack {
                        ClimateView(latitude: spot.latitude, longitude: spot.longitude, timeZone: model.details?.timeZone ?? .current)
                    }
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                }
            }
            .refreshable {
                model.reload()
                try? await Task.sleep(for: .seconds(1))
            }
            .task { model.refresh() }
            .onChange(of: links.requestsRadar, initial: true) { _, isRequested in
                guard isRequested else { return }
                links.requestsRadar = false
                showsRadar = true
            }
        }
    }

    @ViewBuilder
    private var noWeather: some View {
        Section {
            if model.isDenied, model.place == nil {
                Text("Hava için konum izni ver veya yerini elle yaz.")
                Link("Konum iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
                NavigationLink("Yerini yaz") { WeatherSettingsView() }
            } else {
                HStack {
                    Text("Hava alınıyor").foregroundStyle(.secondary)
                    Spacer()
                    ProgressView()
                }
            }
        }
    }

    private func header(_ weather: Weather) -> some View {
        VStack(spacing: 2) {
            Text(model.city ?? "Bulunduğun yer").font(.title2.weight(.semibold))
            Text(model.temperatureText(feels: feels) ?? weather.temperatureText).font(.system(size: 88, weight: .bold))
            Text(weather.summary).font(.headline)
            if let details = model.details {
                let other = feels ? "Gerçek \(weather.temperatureText)" : details.feelsLike.map { "Hissedilen \(degrees($0))" }
                let today = details.days.first.map { "En yüksek \(degrees(high($0))) · En düşük \(degrees(low($0)))" }
                ForEach([other, today].compactMap { $0 }, id: \.self) { Text($0).font(.subheadline) }
                strip(details)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 3)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 200)
        .accessibilityElement(children: .combine)
    }

    /// Nem, rüzgâr, hava kalitesi ve UV, tek bakışta.
    private func strip(_ details: WeatherDetails) -> some View {
        let items: [(name: String, value: String, symbol: String)] = [
            details.humidity.map { ("Nem", "%\($0)", "drop") },
            details.wind.map { ("Rüzgâr", "\(Int($0.rounded())) km/sa", "wind") },
            details.airQuality.map { ("Hava", "\($0)", "aqi.medium") },
            details.uv.map { ("UV", "\(Int($0.rounded()))", "sun.max") },
        ].compactMap { $0 }
        return VStack(spacing: 10) {
            Capsule().fill(.white.opacity(0.35)).frame(height: 1.5)
            HStack(alignment: .top) {
                ForEach(items, id: \.name) { item in
                    VStack(spacing: 2) {
                        Label(item.name, systemImage: item.symbol).font(.caption.weight(.medium)).labelStyle(TightLabel())
                        Text(item.value).font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.top, 14)
    }

    @ViewBuilder
    private func warnings(_ details: WeatherDetails) -> some View {
        let warnings = details.warnings
        if !warnings.isEmpty {
            Section("Uyarılar") {
                ForEach(warnings) { warning in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: warning.kind.symbol).font(.title3).foregroundStyle(.orange).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(warning.kind.title).font(.headline)
                            Text([when(warning.start, details), warning.measure].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                            Text(warning.kind.advice).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func rain(_ details: WeatherDetails) -> some View {
        Section(RainChart.title(details.rainRates)) {
            RainChart(rates: details.rainRates).padding(.vertical, 6)
        }
    }

    private func points(_ hours: some Sequence<WeatherDetails.Hour>) -> [TemperatureLine.Point] {
        hours.map { hour in
            TemperatureLine.Point(
                temperature: feels ? hour.feelsLike ?? hour.weather.temperature : hour.weather.temperature, symbol: hour.weather.symbol,
                note: (hour.chance ?? 0) >= 10 ? hour.chance.map { "%\($0)" } : nil)
        }
    }

    private func dayItems(_ details: WeatherDetails) -> [DayLines.Item] {
        details.days.enumerated().map { index, day in
            DayLines.Item(
                label: index == 0 ? "Bugün" : day.start.formatted(style(details).weekday(.abbreviated)), high: high(day), low: low(day),
                day: day.weather, night: Weather(temperature: day.low, code: day.code, isDay: false))
        }
    }

    @MainActor
    private func shareImage() -> UIImage? {
        guard let weather = model.weather, let details = model.details else { return nil }
        let hours = Array(details.hours.prefix(8))
        let labels = hours.enumerated().map { index, hour in
            index == 0 ? "Şimdi" : hour.start.formatted(style(details).hour(.twoDigits(amPM: .omitted)))
        }
        let card = WeatherShareCard(
            hours: points(hours), hourLabels: labels, days: dayItems(details), source: WeatherProvider.names(details.providers)
        ) {
            header(weather).background(SkyPicture(weather: weather, spot: model.spot))
        }
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage
    }

    private func hours(_ details: WeatherDetails) -> some View {
        let width: CGFloat = 54
        return Section {
            ScrollView(.horizontal) {
                VStack(spacing: 8) {
                    HStack(spacing: 0) {
                        ForEach(Array(details.hours.enumerated()), id: \.offset) { index, hour in
                            Text(index == 0 ? "Şimdi" : hour.start.formatted(style(details).hour(.twoDigits(amPM: .omitted))))
                                .fontWeight(index == 0 ? .bold : .regular)
                                .frame(width: width)
                        }
                    }
                    .font(.footnote)
                    TemperatureLine(points: points(details.hours), noteColor: isColored ? .cyan : .blue, fontSize: 15, isColored: isColored).frame(height: 130)
                    if extra != .none {
                        HStack(spacing: 0) {
                            ForEach(details.hours) { Text(extra.text($0)).frame(width: width) }
                        }
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Saatlik tahmin")
        } footer: {
            Text(["Mavi yüzdeler yağış olasılığı.", extra.unit.map { "Alttaki satır: \($0)." }].compactMap { $0 }.joined(separator: " "))
        }
    }

    /// Sayfanın sonu: aylık ortalamalar düğmesi, altında ortalanmış küçük ayar düğmesi ve kaynaklar.
    private var pages: some View {
        Section {
            if model.spot != nil {
                Button { showsClimate = true } label: {
                    Text("Aylık ortalamalar").fontWeight(.medium).foregroundStyle(Color.primary).frame(maxWidth: .infinity)
                }
            }
        } footer: {
            VStack(spacing: 12) {
                Button { showsSettings = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                        Text("Ayarlar")
                    }
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 140, minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if let details = model.details {
                    let names = details.providers.map(\.name).formatted(.list(type: .and).locale(Self.turkish))
                    VStack(spacing: 3) {
                        Text(details.providers.count > 1 ? "Tahminlerin ortalaması" : "Tahmin verileri").font(.caption)
                        Text(names).font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(.tertiary)
                    .accessibilityElement(children: .combine)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
    }

    private func days(_ details: WeatherDetails) -> some View {
        let lowest = details.days.map(low).min() ?? 0
        let highest = details.days.map(high).max() ?? 1
        return Section("10 günlük tahmin") {
            DayLines(items: dayItems(details), isColored: isColored).padding(.vertical, 8).listRowInsets(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
            ForEach(details.days) { day in
                DisclosureGroup {
                    ForEach(dayFacts(day, details), id: \.name) { LabeledContent($0.name, value: $0.value) }
                } label: {
                    HStack(spacing: 8) {
                        Text(day.start == details.days.first?.start ? "Bugün" : day.start.formatted(style(details).weekday(.abbreviated)))
                            .frame(width: 54, alignment: .leading)
                        Image(systemName: day.weather.symbol).symbolRenderingMode(isColored ? .multicolor : .monochrome).frame(width: 28)
                        Text((day.chance ?? 0) >= 10 ? "%\(day.chance ?? 0)" : "").font(.caption).foregroundStyle(.blue).frame(width: 36)
                        Text(degrees(low(day))).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                        RangeBar(low: low(day), high: high(day), lowest: lowest, highest: highest)
                        Text(degrees(high(day))).fontWeight(.semibold).frame(width: 36, alignment: .leading)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func dayFacts(_ day: WeatherDetails.Day, _ details: WeatherDetails) -> [(name: String, value: String)] {
        [
            ("Hava", day.weather.summary),
            day.rain.map { ("Yağış", "\($0.formatted(.number.precision(.fractionLength(0...1)))) mm") },
            day.gust.map { ("Ani rüzgâr", "\(Int($0.rounded())) km/sa") },
            day.uv.map { ("En yüksek UV", "\(Int($0.rounded())), \(WeatherDetails.uvLevel($0).lowercased(with: Self.turkish))") },
            day.sunrise.map { ("Gün doğumu", clock($0, details)) },
            day.sunset.map { ("Gün batımı", clock($0, details)) },
            ("Ay", MoonPhase(at: day.start.addingTimeInterval(12 * 60 * 60)).title),
        ].compactMap { $0 }
    }

    private struct Fact: Identifiable {
        var id: String { name }
        let name: String
        let value: String
        var note: String?
        let symbol: String
    }

    private func facts(_ details: WeatherDetails) -> some View {
        let moon = MoonPhase(at: .now)
        let today = details.days.first
        let wind: Fact? = details.wind.map { Fact(name: "Rüzgâr", value: "\(Int($0.rounded())) km/sa", note: details.windDirection, symbol: "wind") }
        let gust: Fact? = details.gust.map { Fact(name: "Ani rüzgâr", value: "\(Int($0.rounded())) km/sa", symbol: "tornado") }
        let humidity: Fact? = details.humidity.map { Fact(name: "Nem", value: "%\($0)", symbol: "humidity") }
        let dew: Fact? = details.dewPoint.map { Fact(name: "Çiy noktası", value: degrees($0), symbol: "drop") }
        let uv: Fact? = details.uv.map { Fact(name: "UV", value: "\(Int($0.rounded()))", note: WeatherDetails.uvLevel($0), symbol: "sun.max") }
        let air: Fact? = details.airQuality.map { Fact(name: "Hava kalitesi", value: "\($0)", note: details.airQualityLevel, symbol: "aqi.medium") }
        let clouds: Fact? = details.clouds.map { Fact(name: "Bulutluluk", value: "%\($0)", symbol: "cloud") }
        let rain: Fact? = today?.rain.map {
            Fact(name: "Bugünkü yağış", value: "\($0.formatted(.number.precision(.fractionLength(0...1)))) mm", symbol: "umbrella")
        }
        let pressure: Fact? = details.pressure.map { Fact(name: "Basınç", value: "\($0) hPa", symbol: "gauge.medium") }
        let sight: Fact? = details.visibility.map { Fact(name: "Görüş", value: "\(Int($0.rounded())) km", symbol: "eye") }
        let sunrise: Fact? = today?.sunrise.map { Fact(name: "Gün doğumu", value: clock($0, details), symbol: "sunrise") }
        let sunset: Fact? = today?.sunset.map { Fact(name: "Gün batımı", value: clock($0, details), symbol: "sunset") }
        let phase: Fact? = Fact(name: "Ay", value: moon.title, symbol: moon.symbol)
        let all = [wind, gust, humidity, dew, uv, air, clouds, rain, pressure, sight, sunrise, sunset, phase].compactMap { $0 }
        return Section("Ayrıntılar") {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 18) {
                ForEach(all) { fact in
                    HStack(spacing: 12) {
                        Image(systemName: fact.symbol).font(.title3).foregroundStyle(tint(fact.symbol)).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.name).font(.footnote).foregroundStyle(.secondary)
                            Text(fact.value).font(.body.weight(.semibold))
                            if let note = fact.note { Text(note).font(.footnote) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func tint(_ symbol: String) -> Color {
        switch symbol {
        case "sun.max", "sunrise": isColored ? .yellow : .orange
        case "sunset": .orange
        case "humidity", "drop", "umbrella": isColored ? .cyan : .blue
        default: .secondary
        }
    }

    private static let turkish = Locale(identifier: "tr_TR")

    private func high(_ day: WeatherDetails.Day) -> Double { feels ? day.feelsHigh ?? day.high : day.high }
    private func low(_ day: WeatherDetails.Day) -> Double { feels ? day.feelsLow ?? day.low : day.low }
    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    private func style(_ details: WeatherDetails) -> Date.FormatStyle {
        Date.FormatStyle(locale: Self.turkish, timeZone: details.timeZone)
    }

    private func clock(_ date: Date, _ details: WeatherDetails) -> String {
        date.formatted(style(details).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func when(_ date: Date, _ details: WeatherDetails) -> String {
        date <= .now ? "Şu an" : "\(date.formatted(style(details).weekday(.wide))) \(clock(date, details))"
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

/// Günün en düşük ve en yüksek sıcaklığı, on günün ölçeğinde.
private struct RangeBar: View {
    let low: Double
    let high: Double
    let lowest: Double
    let highest: Double

    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / max(1, highest - lowest)
            Capsule().fill(.quaternary)
            Capsule()
                .fill(LinearGradient(colors: [.blue, .orange], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(6, (high - low) * scale))
                .offset(x: (low - lowest) * scale)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Widget'ın gökyüzü resmi. Resimler yalnızca widget'ın içindedir, yoksa renk geçişi görünür.
private struct SkyPicture: View {
    let weather: Weather
    let spot: (latitude: Double, longitude: Double)?

    var body: some View {
        LinearGradient(
            colors: weather.isDay ? [Color(red: 0.16, green: 0.4, blue: 0.75), Color(red: 0.4, green: 0.62, blue: 0.85)] : [Color(red: 0.05, green: 0.08, blue: 0.2), Color(red: 0.2, green: 0.2, blue: 0.42)],
            startPoint: .top, endPoint: .bottom
        )
        .overlay(alignment: .top) {
            if let picture {
                GeometryReader { space in
                    Image(uiImage: picture).resizable().scaledToFill()
                        .frame(width: space.size.width, height: space.size.height, alignment: .top).clipped()
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var picture: UIImage? {
        let sun = spot.flatMap { SunPhase(latitude: $0.latitude, longitude: $0.longitude, at: .now) }
        guard let folder = Bundle.main.builtInPlugInsURL,
            let bundles = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return nil }
        for bundle in bundles {
            let file = bundle.appending(path: weather.pictureName(sun: sun) + ".jpg")
            if let picture = UIImage(contentsOfFile: file.path) { return picture }
        }
        return nil
    }
}

struct WeatherSettingsView: View {
    @AppStorage(WeatherModel.feelsKey) private var feels = false
    @AppStorage(WeatherModel.hourExtraKey) private var extra = HourExtra.wind
    @AppStorage(WeatherModel.hidesWarningsKey) private var hidesWarnings = false

    var body: some View {
        List {
            Section {
                Picker("Sıcaklık", selection: $feels) {
                    Text("Gerçek").tag(false)
                    Text("Hissedilen").tag(true)
                }
                Picker("Saatlik ek bilgi", selection: $extra) {
                    ForEach(HourExtra.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Uyarıları göster", isOn: Binding(get: { !hidesWarnings }, set: { hidesWarnings = !$0 }))
                NavigationLink("Hava bildirimleri") { WeatherNotificationsView() }
            } footer: {
                Text("Uyarılar tahminden çıkarılır, resmî uyarı için Meteoroloji'ye bak. Hava kalitesi Open-Meteo'dan gelir.")
            }
            ClockWeatherSettings(showsClockRows: false)
        }
        .navigationTitle("Hava ayarları")
        .navigationBarTitleDisplayMode(.inline)
    }
}
