import AppIntents
import Foundation
import StreamCore

/// Widget'taki radyo düğmesi. iPhone uygulamayı ekrana getirmeden başlatır ve bunu onun içinde çalıştırır.
struct ToggleRadio: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Radyoyu çal veya durdur"
    static let isDiscoverable = false

    @Parameter(title: "Radyo")
    var station: String

    /// Radyo bu kadar dakika sonra kapanır.
    @Parameter(title: "Uyku zamanlayıcısı")
    var sleep: Int?

    init() {}

    init(station: RadioStation, sleep: Int?) {
        self.station = station.code ?? ""
        self.sleep = sleep
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RadioRemote.willStart?(sleep)
        if let station = RadioStation(code: station) { await RadioRemote.toggle?(station) }
        return .result()
    }
}

/// Widget'ta seçilen radyoları kendiliğinden gezdirir. Çalarken basılınca durdurur.
struct ToggleRadioTour: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Radyoları gezdir veya durdur"
    static let isDiscoverable = false

    @Parameter(title: "Liste")
    var list: String

    @Parameter(title: "Karışık")
    var isShuffled: Bool

    @Parameter(title: "Süre")
    var seconds: Int

    @Parameter(title: "Kendiliğinden değişmez", default: true)
    var stays: Bool

    @Parameter(title: "Uyku zamanlayıcısı")
    var sleep: Int?

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
        stays = tour.isFixed
        sleep = tour.sleep
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RadioRemote.willStart?(sleep)
        await RadioRemote.toggleTour?(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds, stays: stays, sleep: sleep))
        return .result()
    }
}

/// Önceki veya sonraki radyoya hemen geçer. Radyo çalmıyorsa widget'taki seçimden başlatır.
struct SkipRadio: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Önceki veya sonraki radyo"
    static let isDiscoverable = false

    @Parameter(title: "Adım")
    var step: Int

    /// Widget'ın gezdiği liste veya tek radyosu, metin olarak.
    @Parameter(title: "Seçim")
    var choice: String?

    @Parameter(title: "Uyku zamanlayıcısı")
    var sleep: Int?

    init() {}

    init(_ step: Int, tour: RadioTour?, station: RadioStation?, sleep: Int?) {
        self.step = step
        self.sleep = sleep
        choice = tour?.code ?? station?.code
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RadioRemote.willStart?(sleep)
        await RadioRemote.skip?(step, choice.flatMap(RadioTour.init(code:)), choice.flatMap(RadioStation.init(code:)))
        return .result()
    }
}

/// Çalan radyoda kalır, yeniden basılınca widget'ın listesi kendiliğinden geçer.
struct PinRadio: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Geçişi durdur"
    static let isDiscoverable = false

    /// Widget'ın gezdiği liste, metin olarak.
    @Parameter(title: "Seçim")
    var choice: String?

    init() {}

    init(_ tour: RadioTour?) { choice = tour?.code }

    @MainActor
    func perform() async throws -> some IntentResult {
        let tour = choice.flatMap(RadioTour.init(code:))
        RadioRemote.willStart?(tour?.sleep)
        await RadioRemote.pin?(tour)
        return .result()
    }
}

struct RadioTour: Codable, Equatable, Sendable {
    static let allWorld = "tumDunya"
    static let allTurkey = "tumTurkiye"
    static let favorites = "favoriler"
    /// Hesaplardaki radyolar. Widget yalnızca bu adı bilir, adresleri uygulama bulur.
    static let account = "iptv"
    static let turkey = "turkiye"
    static let world = "dunya"
    /// Her radyo, widget'taki süre listesinden rastgele seçilen bir süre çalar.
    static let automatic = 0
    /// Widget'taki süre listesinin hepsi (`RadioDuration`). Saatlerce aynı radyoda kalmak sık olmasın diye kısalar daha çok çıkar.
    static func randomSeconds() -> Double {
        let short: [Double] = [5, 10, 20, 30, 45, 60, 120, 180, 300]
        let long: [Double] = [600, 1800, 2700, 3600, 7200, 10800, 14400, 18000, 28800]
        return (Int.random(in: 0..<100) < 85 ? short : long).randomElement() ?? 60
    }
    /// Süre yerine çalan şarkının bitmesi beklenir.
    static let untilSongEnds = -1

    /// Yukarıdaki listelerden biri veya bir müzik türünün adı (`RadioGenre`).
    let list: String
    var isShuffled: Bool
    var seconds: Int
    /// Radyo kendiliğinden değişmez, yalnızca ileri ve geri düğmesiyle geçilir. Eski kayıtlarda boştur.
    var stays: Bool?
    /// Uyku zamanlayıcısı, dakika. Seçilmediyse boştur.
    var sleep: Int?

    var isFixed: Bool { stays ?? true }

    /// Aynı seçim hep aynı metni verir, `code` vermeyebilir.
    var signature: String { "\(list)|\(isShuffled)|\(seconds)|\(isFixed)|\(sleep ?? 0)" }

    /// Düğmelerde tek bir metin olarak taşınır.
    var code: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }

    init(list: String, isShuffled: Bool, seconds: Int, stays: Bool, sleep: Int? = nil) {
        self.list = list
        self.isShuffled = isShuffled
        self.seconds = seconds
        self.stays = stays
        self.sleep = sleep
    }

    init?(code: String) {
        guard let data = Data(base64Encoded: code), let tour = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = tour
    }

    static func title(of list: String) -> String? {
        switch list {
        case allWorld: "Dünyadaki tüm radyolar"
        case allTurkey: "Türkiye'deki tüm radyolar"
        case favorites: "Favori radyolarım"
        case account: "IPTV radyolarım"
        case turkey: "Türkiye'de çok dinlenenler"
        case world: "Dünyada çok dinlenenler"
        default:
            if let code = country(of: list) {
                Locale(identifier: "tr").localizedString(forRegionCode: code).map { "\($0) radyoları" }
            } else if let mix = mix(of: list) {
                mix.title
            } else {
                RadioGenre(rawValue: list)?.title
            }
        }
    }

    private static let countryPrefix = "ulke:"

    /// Bir ülkenin bütün radyoları.
    static func list(ofCountry code: String) -> String { countryPrefix + code }

    static func country(of list: String) -> String? {
        list.hasPrefix(countryPrefix) ? String(list.dropFirst(countryPrefix.count)) : nil
    }

    private static let mixPrefix = "turkce:"

    static func list(of mix: TurkishMix) -> String { mixPrefix + mix.rawValue }

    static func mix(of list: String) -> TurkishMix? {
        list.hasPrefix(mixPrefix) ? TurkishMix(rawValue: String(list.dropFirst(mixPrefix.count))) : nil
    }

    /// Bu listelerin tamamı çalınır, ötekilerin en çok dinlenenleri.
    var isWhole: Bool { list == Self.allWorld || list == Self.allTurkey || Self.country(of: list) != nil }
}

/// Uygulama açılırken oynatıcısını buraya bağlar. Widget'ın içinde boştur.
@MainActor
enum RadioRemote {
    /// Düğmelerden önce, widget'ın uyku zamanlayıcısıyla çağrılır.
    static var willStart: (@MainActor (Int?) -> Void)?
    static var toggle: (@MainActor (RadioStation) async -> Void)?
    static var toggleTour: (@MainActor (RadioTour) async -> Void)?
    static var pin: (@MainActor (RadioTour?) async -> Void)?
    static var skip: (@MainActor (Int, RadioTour?, RadioStation?) async -> Void)?
}

extension RadioStation {
    /// Widget uygulamanın kayıtlarını okuyamaz, bu yüzden radyo bütün bilgisiyle tek bir metinde taşınır.
    var code: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }

    init?(code: String) {
        guard let data = Data(base64Encoded: code), let station = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = station
    }
}
