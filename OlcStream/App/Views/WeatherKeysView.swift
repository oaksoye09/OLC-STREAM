import StreamCore
import SwiftUI

/// Anahtar isteyen hava kaynakları. Anahtarı boş olan kaynağa hiç sorulmaz.
struct WeatherKeysView: View {
    var body: some View {
        Form {
            Section {
                ForEach(WeatherModel.keyedProviders) { WeatherKeyRow(source: $0) }
            } footer: {
                Text(tr("Yalnızca elindekileri ekle, boş olanlar kullanılmaz. \"Çalışıyor\" o siteden hava geldiğini gösterir. Yeni alınan anahtarın açılması biraz sürebilir. Süresi biten anahtar ortalamaya girmez, çöp kutusuna basıp silebilirsin. Anahtarlar bu iPhone'da ve şifreli yedeğinde durur, yalnızca kendi sitesine gönderilir."))
            }
            Section(tr("Anahtar alınan siteler")) {
                ForEach(WeatherModel.keyedProviders) { source in
                    if let page = source.keyPage { Link(source.name, destination: page) }
                }
            }
        }
        .navigationTitle(tr("Hava anahtarları"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeatherKeyRow: View {
    let source: WeatherProvider
    @Environment(WeatherModel.self) private var model
    @AppStorage private var key: String

    init(source: WeatherProvider) {
        self.source = source
        _key = AppStorage(wrappedValue: "", WeatherModel.keyName(source))
    }

    private var isFilled: Bool { !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var isWorking: Bool { isFilled && model.providers.contains(source) }

    /// Kutu doluyken içindeki yazı görünmez, bu yüzden sitenin adı hep üstünde durur.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(source.name)
                Spacer()
                if isFilled {
                    // Form içindeki Label simgeyi yazıdan uzağa koyar.
                    HStack(spacing: 4) {
                        Image(systemName: isWorking ? "checkmark.circle.fill" : "key.fill").accessibilityHidden(true)
                        Text(isWorking ? tr("Çalışıyor") : tr("Girildi"))
                    }
                    .font(.caption)
                    .foregroundStyle(isWorking ? Color.green : Color.secondary)
                }
            }
            HStack {
                SecureField(tr("Anahtarı buraya yapıştır"), text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(tr("\(source.name) anahtarı"))
                    .onSubmit { model.reload() }
                if isFilled {
                    Button(tr("Sil"), systemImage: "trash", role: .destructive) { key = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityLabel(tr("\(source.name) anahtarını sil"))
                }
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .onChange(of: key) { old, new in
            // Yapıştırınca klavyede onay beklenmez, harf harf yazarken sorulmaz.
            if new.isEmpty || new.count - old.count > 5 { model.reload() }
        }
    }
}

extension WeatherProvider {
    fileprivate var keyPage: URL? {
        switch self {
        case .openMeteo, .metNorway: nil
        case .openWeather: URL(string: "https://home.openweathermap.org/api_keys")
        case .foreca: URL(string: "https://developer.foreca.com/")
        case .weatherAPI: URL(string: "https://www.weatherapi.com/my/")
        case .pirateWeather: URL(string: "https://pirateweather.net/")
        case .tomorrow: URL(string: "https://www.tomorrow.io/weather-api/")
        case .visualCrossing: URL(string: "https://www.visualcrossing.com/account")
        case .weatherbit: URL(string: "https://www.weatherbit.io/pricing")
        }
    }
}
