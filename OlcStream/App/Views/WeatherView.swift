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
    @State private var showsPlaces = false
    @State private var showsSettings = false
    @State private var showsMoon = false
    /// On günlük grafikte seçilen gün, 0 bugün.
    @State private var chosenDay = 0
    /// Saatlik çizgisi açılan ölçü.
    @State private var measure: WeatherMeasure?
    @State private var shared: UIImage?
    /// Sayfanın zemini havanın rengindedir ve hep koyu görünümdedir, bu yüzden simgeler renklidir.
    private let isColored = true

    var body: some View {
        NavigationStack {
            List {
                if let weather = model.weather {
                    Section {
                        header(weather)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                } else {
                    noWeather
                }
                Group {
                    if let details = model.details {
                        if !hidesWarnings { warnings(details) }
                        if details.isRainNear { rain(details) }
                        hours(details)
                        days(details)
                        WeatherCards(details: details, spot: moonSpot, openWind: { measure = .wind }, openMoon: { showsMoon = true })
                        facts(details)
                    }
                    pages
                }
                .listRowBackground(cardColor)
                .listRowSeparatorTint(.white.opacity(0.22))
            }
            .scrollContentBackground(.hidden)
            .softTopEdge()
            .background { SkyBackground(picture: skyName).ignoresSafeArea() }
            .navigationTitle("Hava")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Radar tek dokunuşla açılır.
                if model.spot != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Radar", systemImage: "globe.europe.africa.fill") { showsRadar = true }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Şehirler", systemImage: "list.bullet") { showsPlaces = true }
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
            .navigationDestination(isPresented: $showsMoon) { MoonView(spot: moonSpot, timeZone: model.details?.timeZone ?? .current) }
            .navigationDestination(item: $measure) { measure in
                if let spot = model.spot { WeatherChartView(latitude: spot.latitude, longitude: spot.longitude, measure: measure) }
            }
            .navigationDestination(isPresented: $showsSettings) { WeatherSettingsView() }
            .navigationDestination(isPresented: $showsPlaces) { WeatherPlacesView() }
            .sheet(isPresented: $showsClimate) {
                if let spot = model.spot {
                    NavigationStack {
                        ClimateView(latitude: spot.latitude, longitude: spot.longitude, timeZone: model.details?.timeZone ?? .current)
                    }
                    .presentationDetents([.height(480)])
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
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }

    private var skyName: String? {
        model.weather?.pictureName(sun: model.spot.flatMap { SunPhase(latitude: $0.latitude, longitude: $0.longitude, at: .now) })
    }

    private var cardColor: Color {
        if let card = skyName.flatMap({ SkyTones(picture: $0).card }) { return Color(code: card).opacity(0.32) }
        return model.weather?.isDay == true ? Color.black.opacity(0.18) : Color.white.opacity(0.08)
    }

    private var moonSpot: MoonSky.Spot? { model.spot.map { MoonSky.Spot(latitude: $0.latitude, longitude: $0.longitude) } }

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
                    Text("Tahminler: \(WeatherProvider.names(details.providers)). Hava kalitesi: Open-Meteo. Uyarılar tahminden çıkarılır, resmî uyarı için Meteoroloji'ye bak.")
                        .font(.footnote)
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
            VStack(alignment: .leading, spacing: 14) {
                DayLines(items: dayItems(details), isColored: isColored, chosen: $chosenDay)
                if details.days.indices.contains(chosenDay) { chosenDayText(details.days[chosenDay], details) }
            }
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
            ForEach(details.days) { day in
                DisclosureGroup {
                    ForEach(dayFacts(day, details), id: \.name) { LabeledContent($0.name, value: $0.value) }
                } label: {
                    HStack(spacing: 8) {
                        Text(day.start == details.days.first?.start ? "Bugün" : day.start.formatted(style(details).weekday(.abbreviated)))
                            .frame(width: 54, alignment: .leading)
                        Image(systemName: day.weather.symbol).symbolRenderingMode(isColored ? .multicolor : .monochrome).frame(width: 28)
                        Text((day.chance ?? 0) >= 10 ? "%\(day.chance ?? 0)" : "").font(.caption).foregroundStyle(.cyan).frame(width: 36)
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

    /// Grafikte seçilen günün özeti.
    private func chosenDayText(_ day: WeatherDetails.Day, _ details: WeatherDetails) -> some View {
        let isToday = day.start == details.days.first?.start
        let name = isToday ? "Bugün" : day.start.formatted(style(details).weekday(.wide).day().month(.wide))
        var parts = [day.weather.summary, "\(degrees(low(day))) / \(degrees(high(day)))"]
        if let chance = day.chance, chance >= 10 { parts.append("yağış %\(chance)") }
        if let gust = day.gust { parts.append("ani rüzgâr \(Int(gust.rounded())) km/sa") }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.subheadline.weight(.semibold))
            Text(parts.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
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
        /// Dokununca açılan saatlik çizgi.
        var measure: WeatherMeasure?
    }

    private func facts(_ details: WeatherDetails) -> some View {
        let today = details.days.first
        let feeling: Fact? = details.feelsLike.map {
            Fact(name: "Hissedilen", value: degrees($0), note: details.feelsReason, symbol: "thermometer.medium", measure: .feelsLike)
        }
        let humidity: Fact? = details.humidity.map { Fact(name: "Nem", value: "%\($0)", symbol: "humidity", measure: .humidity) }
        let dew: Fact? = details.dewPoint.map { Fact(name: "Çiy noktası", value: degrees($0), symbol: "drop", measure: .dewPoint) }
        let uv: Fact? = details.uv.map { Fact(name: "UV", value: "\(Int($0.rounded()))", note: WeatherDetails.uvLevel($0), symbol: "sun.max", measure: .uv) }
        let air: Fact? = details.airQuality.map { Fact(name: "Hava kalitesi", value: "\($0)", note: details.airQualityLevel, symbol: "aqi.medium") }
        let clouds: Fact? = details.clouds.map { Fact(name: "Bulutluluk", value: "%\($0)", symbol: "cloud", measure: .clouds) }
        let rain: Fact? = today?.rain.map {
            Fact(name: "Bugünkü yağış", value: "\($0.formatted(.number.precision(.fractionLength(0...1)))) mm", symbol: "umbrella", measure: .rain)
        }
        let pressure: Fact? = details.pressure.map { Fact(name: "Basınç", value: "\($0) hPa", symbol: "gauge.medium", measure: .pressure) }
        let sight: Fact? = details.visibility.map { Fact(name: "Görüş", value: "\(Int($0.rounded())) km", symbol: "eye", measure: .visibility) }
        let all = [feeling, humidity, dew, uv, air, clouds, rain, pressure, sight].compactMap { $0 }
        return Section {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 18) {
                ForEach(all) { fact in
                    Button { measure = fact.measure } label: { HStack(spacing: 12) {
                        Image(systemName: fact.symbol).font(.title3).foregroundStyle(tint(fact.symbol)).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.name).font(.footnote).foregroundStyle(.secondary)
                            Text(fact.value).font(.body.weight(.semibold))
                            if let note = fact.note { Text(note).font(.footnote).multilineTextAlignment(.leading) }
                        }
                    }.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .disabled(fact.measure == nil)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        } header: {
            Text("Ayrıntılar")
        } footer: {
            Text("Saatlik çizgisi için dokun.")
        }
    }

    private func tint(_ symbol: String) -> Color {
        switch symbol {
        case "sun.max": isColored ? .yellow : .orange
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
                .fill(LinearGradient(colors: Self.colors(from: low, to: high), startPoint: .leading, endPoint: .trailing))
                .frame(width: max(6, (high - low) * scale))
                .offset(x: (low - lowest) * scale)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    /// iPhone'un Hava Durumu'ndaki gibi her sıcaklığın kendi rengi var: soğuk mavi, ılık yeşil, sıcak turuncu.
    private static let scale: [(degrees: Double, color: SIMD3<Double>)] = [
        (-15, [0.36, 0.42, 0.90]), (0, [0.36, 0.68, 0.96]), (5, [0.48, 0.79, 0.88]), (10, [0.55, 0.82, 0.70]),
        (16, [0.73, 0.82, 0.44]), (21, [0.96, 0.82, 0.30]), (28, [0.98, 0.60, 0.22]), (36, [0.93, 0.30, 0.25]),
    ]

    private static func colors(from low: Double, to high: Double) -> [Color] {
        (0...4).map { step in
            let value = color(at: low + (high - low) * Double(step) / 4)
            return Color(red: value.x, green: value.y, blue: value.z)
        }
    }

    private static func color(at degrees: Double) -> SIMD3<Double> {
        guard let next = scale.firstIndex(where: { $0.degrees >= degrees }) else { return scale[scale.count - 1].color }
        guard next > 0 else { return scale[0].color }
        let (cold, warm) = (scale[next - 1], scale[next])
        let share = (degrees - cold.degrees) / (warm.degrees - cold.degrees)
        return cold.color + (warm.color - cold.color) * share
    }
}

private extension View {
    /// Kaydırınca üstte sert bir çizgi görünmesin.
    @ViewBuilder
    func softTopEdge() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }
}

private extension Color {
    /// 0xRRGGBB
    init(code: UInt32) {
        self.init(red: Double((code >> 16) & 0xFF) / 255, green: Double((code >> 8) & 0xFF) / 255, blue: Double(code & 0xFF) / 255)
    }
}

/// Sayfanın arkası: üstte havanın gökyüzü resmi, aşağı doğru aynı havanın rengine karışır.
private struct SkyBackground: View {
    /// Hava henüz bilinmiyorsa boştur.
    let picture: String?
    @State private var image: UIImage?
    private static let fade: [Gradient.Stop] = [
        .init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.3), .init(color: .clear, location: 0.58),
    ]

    var body: some View {
        let tones = SkyTones(picture: picture ?? "")
        GeometryReader { space in
            let side = max(space.size.width, space.size.height * 0.72)
            LinearGradient(stops: stops(tones), startPoint: .top, endPoint: .bottom)
            if let image {
                // Güneş ve ay resmin sağ üstündedir, kırpılmasın.
                Image(uiImage: image).resizable()
                    .frame(width: side, height: side)
                    // Resmin en sağında siyah bir çizgi var, dışarıda kalsın.
                    .offset(x: 4)
                    .frame(width: space.size.width, height: side, alignment: .trailing)
                    .clipped()
                    .mask { LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom) }
                    // Gündüz resimleri açık renklidir, beyaz yazı okunsun.
                    .opacity(tones.middle != nil ? 0.3 : picture?.hasSuffix("gunduz") == true ? 0.5 : 0.8)
                    // Üstteki düğmelerin altında kalmasın.
                    .offset(y: 40)
                    // Doğuş ve batışta resmin pembesi değil, yalnızca bulutları görünür.
                    .blendMode(tones.middle != nil ? .luminosity : .normal)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: picture)
        .task(id: picture) {
            let next = picture.flatMap(SkyPicture.image)
            withAnimation(.easeInOut(duration: 0.4)) { image = next }
        }
        .accessibilityHidden(true)
    }

    private func stops(_ tones: SkyTones) -> [Gradient.Stop] {
        guard let middle = tones.middle else {
            return [.init(color: Color(code: tones.top), location: 0.45), .init(color: Color(code: tones.bottom), location: 1)]
        }
        return [
            .init(color: Color(code: tones.top), location: 0), .init(color: Color(code: middle), location: 0.5),
            .init(color: Color(code: tones.bottom), location: 1),
        ]
    }
}

/// Paylaşılan resimdeki gökyüzü, widget'ınkiyle aynıdır. Resimler yalnızca widget'ın içindedir, yoksa renk geçişi görünür.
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
        Self.image(weather.pictureName(sun: spot.flatMap { SunPhase(latitude: $0.latitude, longitude: $0.longitude, at: .now) }))
    }

    static func image(_ name: String) -> UIImage? {
        guard let folder = Bundle.main.builtInPlugInsURL,
            let bundles = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return nil }
        for bundle in bundles {
            let file = bundle.appending(path: name + ".jpg")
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
            }
            ClockWeatherSettings(showsClockRows: false)
        }
        .navigationTitle("Hava ayarları")
        .navigationBarTitleDisplayMode(.inline)
    }
}
