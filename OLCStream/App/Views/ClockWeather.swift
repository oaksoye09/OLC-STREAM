import StreamCore
import SwiftUI

/// Yayının köşesindeki saat ve hava. İkisi ayrı ayrı kapatılabilir.
struct ClockWeatherBadge: View {
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true

    var body: some View {
        HStack(spacing: 8) {
            if showsWeather, let weather = model.weather {
                Label(weather.temperatureText, systemImage: weather.symbol)
                    .accessibilityLabel("Hava: \(weather.temperatureText), \(weather.summary)")
            }
            if showsClock { ClockText() }
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 3)
        .allowsHitTesting(false)
        .refreshesWeather(showsWeather)
    }
}

extension View {
    /// Sekmelerin en üstünde, arama alanının da üstünde duran hava ve saat.
    func weatherOnTop() -> some View {
        safeAreaInset(edge: .top, spacing: 0) { ClockWeatherRow() }
    }

    /// Büyük sayfa adı hava satırının altında durur, sistemin başlığı hep en üstte kalırdı.
    func weatherOnTop(above title: String) -> some View {
        modifier(WeatherAndTitle(title: title))
    }
}

private struct WeatherAndTitle: ViewModifier {
    let title: String
    /// Kaydırınca ad kapanır, listeye yer açılır.
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        scrolling(content)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ClockWeatherRow()
                    if !isScrolled {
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

/// Sekmelerin üstündeki şehir, hava ve saat satırı.
struct ClockWeatherRow: View {
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true

    private var weather: Weather? { showsWeather ? model.weather : nil }

    var body: some View {
        Group {
            if weather != nil || showsClock {
                HStack {
                    if let weather {
                        Label {
                            Text([model.city, weather.temperatureText, weather.summary].compactMap { $0 }.joined(separator: " · "))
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
                    Spacer()
                    if showsClock { ClockText().fontWeight(.semibold).monospacedDigit() }
                }
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .glass(in: .capsule)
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
    @Environment(WeatherModel.self) private var model
    @AppStorage(WeatherModel.clockKey) private var showsClock = true
    @AppStorage(WeatherModel.weatherKey) private var showsWeather = true
    @AppStorage(WeatherModel.providerKey) private var provider = ""
    @AppStorage(WeatherModel.openWeatherKey) private var openWeatherKey = ""
    @AppStorage(WeatherModel.forecaKey) private var forecaKey = ""
    @State private var placeText = ""
    @State private var isSearching = false
    @State private var placeNotFound = false

    var body: some View {
        Section {
            Toggle("Yayında saati göster", isOn: $showsClock)
            Toggle("Hava durumunu göster", isOn: $showsWeather)
            if showsWeather {
                Picker("Hava kaynağı", selection: $provider) {
                    Text("Dinamik").tag("")
                    ForEach(WeatherProvider.allCases) { Text($0.name).tag($0.rawValue) }
                }
                keyField("OpenWeather anahtarı (isteğe bağlı)", text: $openWeatherKey)
                keyField("Foreca anahtarı (isteğe bağlı)", text: $forecaKey)
                if let provider = model.provider {
                    LabeledContent("Şu an gösterilen", value: provider.name)
                }
            }
            if showsWeather { place }
        } header: {
            Text("Saat ve hava durumu")
        } footer: {
            Text("Canlı kanalın köşesinde ve Canlı sekmesinin üstünde görünür. Dinamik, bütün kaynaklara sorar ve uçta kalanı eler. OpenWeather ve Foreca için openweathermap.org ve developer.foreca.com'dan ücretsiz anahtar alınır. Yerini elle eklersen konum izni gerekmez. Konumun yaklaşık on kilometreye yuvarlanıp sorulan kaynağa gönderilir, şehir adını Apple bulur.")
        }
        .onChange(of: provider) { model.reload() }
    }

    private func keyField(_ title: String, text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit { model.reload() }
    }

    @ViewBuilder
    private var place: some View {
        LabeledContent("Konum", value: model.place?.name ?? model.city ?? "Telefonun konumu")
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
        if model.place == nil, model.isDenied {
            Link("Konum iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
        } else {
            Button("Telefonun konumunu kullan", systemImage: "location") { model.useCurrentLocation() }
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

private struct ClockText: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(context.date, format: .dateTime.hour().minute())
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
