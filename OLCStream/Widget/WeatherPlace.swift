import AppIntents
@preconcurrency import CoreLocation
import StreamCore

/// Hava widget'larının yeri: telefonun konumu veya seçilen il, ilçe.
struct WeatherPlace: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Konum"
    static let defaultQuery = WeatherPlaceQuery()
    static let current = WeatherPlace(id: "")

    /// Yerin adı. Boşsa telefonun konumu.
    let id: String

    var isCurrent: Bool { id.isEmpty }

    var displayRepresentation: DisplayRepresentation {
        isCurrent ? DisplayRepresentation(title: "Mevcut konum") : DisplayRepresentation(title: "\(id)")
    }

    func location() async -> CLLocation? {
        if isCurrent { return await WidgetLocation.current() }
        // Ordu, Batman gibi adlar başka yerlerle karışmasın.
        let address = Self.provinces.contains(id) ? "\(id), Türkiye" : id
        return try? await CLGeocoder().geocodeAddressString(address).first?.location
    }

    static let provinces = [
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

    /// İlçeler listede yoktur, yazılan ad olduğu gibi de seçilebilir.
    func entities(matching text: String) async throws -> [WeatherPlace] {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return try await suggestedEntities() }
        let found = WeatherPlace.provinces.filter { $0.searchKey.contains(name.searchKey) }
        let isProvince = found.contains { $0.searchKey == name.searchKey }
        return (found + (isProvince ? [] : [name])).map { WeatherPlace(id: $0) }
    }

    func suggestedEntities() async throws -> [WeatherPlace] {
        [.current] + WeatherPlace.provinces.map { WeatherPlace(id: $0) }
    }

    func defaultResult() async -> WeatherPlace? { .current }
}
