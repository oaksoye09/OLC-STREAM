import AppIntents
@preconcurrency import CoreLocation
import StreamCore

/// Hava widget'larının yeri: telefonun konumu veya ev.
struct WeatherPlace: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Konum"
    static let defaultQuery = WeatherPlaceQuery()
    static let current = WeatherPlace(id: "")

    /// Yerin adı. Boşsa telefonun konumu.
    let id: String

    var isCurrent: Bool { id.isEmpty }

    var displayRepresentation: DisplayRepresentation {
        if isCurrent { return DisplayRepresentation(title: "Mevcut konum") }
        return id == Self.home ? DisplayRepresentation(title: "\(id) (ev)") : DisplayRepresentation(title: "\(id)")
    }

    func location() async -> CLLocation? {
        if isCurrent { return await WidgetLocation.current() }
        Self.home = id
        // Ordu, Batman gibi adlar başka yerlerle karışmasın.
        let address = Self.provinces.contains(id) ? "\(id), Türkiye" : id
        return try? await CLGeocoder().geocodeAddressString(address).first?.location
    }

    /// Widget'ta son seçilen yer. Yalnızca telefonda durur.
    static var home: String? {
        get { UserDefaults.standard.string(forKey: "evKonumu") }
        set { UserDefaults.standard.set(newValue, forKey: "evKonumu") }
    }

    private static let provinces = [
        "Adana", "Adıyaman", "Afyonkarahisar", "Ağrı", "Aksaray", "Amasya", "Ankara", "Antalya", "Ardahan", "Artvin", "Aydın",
        "Balıkesir", "Bartın", "Batman", "Bayburt", "Bilecik", "Bingöl", "Bitlis", "Bolu", "Burdur", "Bursa", "Çanakkale",
        "Çankırı", "Çorum", "Denizli", "Diyarbakır", "Düzce", "Edirne", "Elazığ", "Erzincan", "Erzurum", "Eskişehir",
        "Gaziantep", "Giresun", "Gümüşhane", "Hakkâri", "Hatay", "Iğdır", "Isparta", "İstanbul", "İzmir", "Kahramanmaraş",
        "Karabük", "Karaman", "Kars", "Kastamonu", "Kayseri", "Kilis", "Kırıkkale", "Kırklareli", "Kırşehir", "Kocaeli",
        "Konya", "Kütahya", "Malatya", "Manisa", "Mardin", "Mersin", "Muğla", "Muş", "Nevşehir", "Niğde", "Ordu", "Osmaniye",
        "Rize", "Sakarya", "Samsun", "Siirt", "Sinop", "Sivas", "Şanlıurfa", "Şırnak", "Tekirdağ", "Tokat", "Trabzon",
        "Tunceli", "Uşak", "Van", "Yalova", "Yozgat", "Zonguldak",
    ]
}

struct WeatherPlaceQuery: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [WeatherPlace] { ids.map { WeatherPlace(id: $0) } }

    /// Yazılan il veya ilçe olduğu gibi seçilir.
    func entities(matching text: String) async throws -> [WeatherPlace] {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return try await suggestedEntities() }
        return [WeatherPlace(id: name)]
    }

    /// Ev henüz seçilmediyse telefonun bulunduğu ilçe önerilir, evdeyken tek dokunuşla seçilir.
    func suggestedEntities() async throws -> [WeatherPlace] {
        if let home = WeatherPlace.home { return [.current, WeatherPlace(id: home)] }
        guard let here = await WidgetLocation.current(), let district = await WeatherWidgetProvider.district(at: here) else { return [.current] }
        return [.current, WeatherPlace(id: district)]
    }

    func defaultResult() async -> WeatherPlace? { .current }
}
