@preconcurrency import CoreLocation
import Observation
import StreamCore

/// Bulunulan yerin hava durumu. Konum yalnızca hava açıkken ve uygulama kullanılırken istenir.
@MainActor
@Observable
final class WeatherModel: NSObject {
    static let clockKey = "yayindaSaat"
    static let weatherKey = "havaDurumu"
    static let dateKey = "saatYanindaTarih"
    static let providerKey = "havaKaynagi"
    static let openWeatherKey = "openWeatherAnahtari"
    static let forecaKey = "forecaAnahtari"

    private static let lastCodeKey = "sonHavaKodu"
    private static let lastDateKey = "sonHavaZamani"

    static let placeKey = "havaYeri"
    /// Yağmur bildirimi arka planda konum soramaz, son yer yaklaşık on kilometreye yuvarlanıp telefonda tutulur.
    private static let lastSpotKey = "sonHavaKonumu"

    static var lastSpot: (latitude: Double, longitude: Double)? {
        guard let spot = UserDefaults.standard.array(forKey: lastSpotKey) as? [Double], spot.count == 2 else { return nil }
        return (spot[0], spot[1])
    }

    /// Kullanıcının elle yazdığı yer.
    struct Place: Codable {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    /// Boşsa telefonun konumu kullanılır.
    private(set) var place: Place?
    private(set) var weather: Weather?
    private(set) var city: String?
    /// Önümüzdeki altı saatte yağış olasılığı, yüzde.
    private(set) var rainChance: Int?
    /// Gösterilen havanın geldiği yer.
    /// Gösterilen havanın geldiği yerler.
    private(set) var providers: [WeatherProvider] = []
    private(set) var isDenied = false
    /// Rüzgâr, saatlik ve on günlük tahmin, uyarılar.
    private(set) var details: WeatherDetails?

    static let feelsKey = "havaHissedilen"
    static let hourExtraKey = "havaSaatlikBilgi"
    static let hidesWarningsKey = "havaUyariGizle"

    /// Seçilen kaynağın tahmini, "Dinamik"te kaynakların ortalaması.
    static func loadDetails(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> WeatherDetails {
        let defaults = UserDefaults.standard
        return try await WeatherDetails.load(
            latitude: latitude, longitude: longitude, chosen: WeatherProvider(rawValue: defaults.string(forKey: providerKey) ?? ""),
            forecaKey: defaults.string(forKey: forecaKey) ?? "",
            openWeatherKey: defaults.string(forKey: openWeatherKey) ?? "", http: http)
    }

    /// Tahminin ve radarın sorulduğu yer.
    var spot: (latitude: Double, longitude: Double)? {
        if let place { return (place.latitude, place.longitude) }
        return isFixed ? (41, 29) : Self.lastSpot
    }

    /// Seçime göre ölçülen veya hissedilen sıcaklık.
    func temperatureText(feels: Bool) -> String? {
        guard let weather else { return nil }
        guard feels, let feelsLike = details?.feelsLike else { return weather.temperatureText }
        return "\(Int(feelsLike.rounded()))°"
    }

    @ObservationIgnored private let http: any HTTPFetching
    /// Hazır içerikle açılan ekranlarda konum sorulmaz.
    @ObservationIgnored private let isFixed: Bool
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var updated = Date.distantPast
    /// Yer değişince önceki yerin geç gelen havası gösterilmez.
    @ObservationIgnored private var request = 0

    init(http: any HTTPFetching) {
        self.http = http
        isFixed = false
        super.init()
        place = Self.savedPlace
    }

    init(fixed weather: Weather, city: String, http: any HTTPFetching) {
        self.http = http
        isFixed = true
        super.init()
        self.weather = weather
        self.city = city
    }

    private static var savedPlace: Place? {
        UserDefaults.standard.data(forKey: placeKey).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    /// Yazılan il veya ilçeyi bulur, konum izni gerektirmez. Bulunamazsa `false` döner.
    func choosePlace(_ text: String) async -> Bool {
        guard let found = try? await CLGeocoder().geocodeAddressString(text).first, let location = found.location
        else { return false }
        let name = [found.subLocality, found.subAdministrativeArea, found.locality, found.administrativeArea]
            .compactMap { $0 }.first { $0.searchKey == text.searchKey }
        setPlace(
            Place(
                name: name ?? found.locality ?? text, latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude))
        return true
    }

    /// Telefonun konumuna döner, gerekirse izin sorar.
    func useCurrentLocation() {
        setPlace(nil)
    }

    /// Yedekten gelen yeri okur.
    func reloadPlace() {
        place = Self.savedPlace
        reload()
    }

    private func setPlace(_ place: Place?) {
        self.place = place
        UserDefaults.standard.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.placeKey)
        request += 1
        weather = nil
        city = nil
        rainChance = nil
        details = nil
        providers = []
        UserDefaults.standard.removeObject(forKey: Self.lastDateKey)
        reload()
    }

    /// Hava yarım saatten eskiyse yenilenir. Gerekirse konum izni sorulur.
    func refresh() {
        #if DEBUG
        if isFixed, details == nil {
            Task { details = try? await WeatherDetails.load(latitude: 41, longitude: 29, http: URLSessionFetcher()) }
        }
        #endif
        guard !isFixed, Date.now.timeIntervalSince(updated) > 30 * 60 else { return }
        if let place {
            Task { await load(CLLocation(latitude: place.latitude, longitude: place.longitude), name: place.name) }
            return
        }
        if manager == nil {
            let manager = CLLocationManager()
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            self.manager = manager
            // Temsilci atanınca sistem izin durumunu hemen bildirir, istek oradan başlar.
            manager.delegate = self
        } else {
            requestLocation()
        }
    }

    /// Daha önce konum izni verildiyse yeniler, izin sormaz.
    func refreshIfAllowed() {
        guard !isFixed, place != nil || [.authorizedWhenInUse, .authorizedAlways].contains(CLLocationManager().authorizationStatus)
        else { return }
        refresh()
    }

    /// Şimdiki hava, yoksa son üç saatte öğrenilen.
    var recentCode: Int? {
        if let weather { return weather.code }
        let defaults = UserDefaults.standard
        guard let date = defaults.object(forKey: Self.lastDateKey) as? Date,
            Date.now.timeIntervalSince(date) < 3 * 60 * 60
        else { return nil }
        return defaults.object(forKey: Self.lastCodeKey) as? Int
    }

    /// Kaynak veya anahtar değişince beklemeden yeniler.
    func reload() {
        updated = .distantPast
        refresh()
    }

    private func requestLocation() {
        guard let manager, place == nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            isDenied = false
            manager.requestLocation()
        default:
            isDenied = true
            weather = nil
            city = nil
        }
    }

    /// `name` verilmezse yerin adı konumdan bulunur.
    private func load(_ location: CLLocation, name: String? = nil) async {
        request += 1
        let current = request
        let coordinate = location.coordinate
        let defaults = UserDefaults.standard
        defaults.set([coordinate.latitude, coordinate.longitude].map { ($0 * 10).rounded() / 10 }, forKey: Self.lastSpotKey)
        let report = await WeatherProvider.current(
            latitude: coordinate.latitude, longitude: coordinate.longitude,
            chosen: WeatherProvider(rawValue: defaults.string(forKey: Self.providerKey) ?? ""),
            keys: [
                .openWeather: defaults.string(forKey: Self.openWeatherKey) ?? "",
                .foreca: defaults.string(forKey: Self.forecaKey) ?? "",
            ], http: http)
        guard current == request else { return }
        guard let report else {
            // Seçilen kaynak yanıt vermiyorsa eskimiş hava doğruymuş gibi durmaz.
            if Date.now.timeIntervalSince(updated) > 3 * 60 * 60 { weather = nil; providers = [] }
            return
        }
        weather = report.weather
        providers = report.providers
        updated = .now
        async let newDetails = try? Self.loadDetails(latitude: coordinate.latitude, longitude: coordinate.longitude, http: http)
        defaults.set(report.weather.code, forKey: Self.lastCodeKey)
        defaults.set(Date.now, forKey: Self.lastDateKey)
        let forecast = try? await RainForecast.load(latitude: coordinate.latitude, longitude: coordinate.longitude, http: http)
        guard current == request else { return }
        rainChance = forecast?.chance
        let latest = await newDetails
        guard current == request else { return }
        details = latest ?? details
        // Üstteki satırla sayfa aynı tahmini göstersin.
        if let chance = latest?.hours.prefix(6).compactMap(\.chance).max() { rainChance = chance }
        if let name {
            city = name
            return
        }
        let found = try? await CLGeocoder().reverseGeocodeLocation(location).first
        guard current == request else { return }
        // İl yerine ilçe gösterilir. İlçenin hangi alanda geldiği ülkeye göre değişir.
        let province = found?.administrativeArea
        let district = [found?.subAdministrativeArea, found?.locality, found?.subLocality]
            .compactMap { $0 }.first { $0 != province }
        city = district ?? province ?? city
    }
}

// Konum yöneticisi ana iş parçacığında kurulduğu için bildirimleri de orada gelir.
extension WeatherModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { requestLocation() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            if place == nil { await load(location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Konum bulunamadıysa eldeki hava kalır, sonraki yenilemede yeniden denenir.
    }
}
