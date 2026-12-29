import AppIntents
import Foundation
import StreamCore

/// Widget'taki radyo düğmesi. iPhone uygulamayı ekrana getirmeden başlatır ve bunu onun içinde çalıştırır.
struct ToggleRadio: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Radyoyu çal veya durdur"
    static let isDiscoverable = false

    @Parameter(title: "Radyo")
    var station: String

    init() {}

    init(station: RadioStation) {
        self.station = station.code ?? ""
    }

    @MainActor
    func perform() async throws -> some IntentResult {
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

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
        stays = tour.isFixed
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await RadioRemote.toggleTour?(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds, stays: stays))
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

    init() {}

    init(_ step: Int, tour: RadioTour?, station: RadioStation?) {
        self.step = step
        choice = tour?.code ?? station?.code
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await RadioRemote.skip?(step, choice.flatMap(RadioTour.init(code:)), choice.flatMap(RadioStation.init(code:)))
        return .result()
    }
}

/// Radyo çalarken widget'tan karışık/sıralı veya geçiş süresi değiştirilir, çalan radyo kesilmez.
struct ChangeRadioTour: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Radyo geçişini değiştir"
    static let isDiscoverable = false

    @Parameter(title: "Liste")
    var list: String

    @Parameter(title: "Karışık")
    var isShuffled: Bool

    @Parameter(title: "Süre")
    var seconds: Int

    @Parameter(title: "Kendiliğinden değişmez", default: true)
    var stays: Bool

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
        stays = tour.isFixed
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await RadioRemote.changeTour?(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds, stays: stays))
        return .result()
    }
}

struct RadioTour: Codable, Equatable, Sendable {
    static let favorites = "favoriler"
    static let turkey = "turkiye"
    static let world = "dunya"

    /// Yukarıdaki listelerden biri veya bir müzik türünün adı (`RadioGenre`).
    let list: String
    var isShuffled: Bool
    var seconds: Int
    /// Radyo kendiliğinden değişmez, yalnızca ileri ve geri düğmesiyle geçilir. Eski kayıtlarda boştur.
    var stays: Bool?

    var isFixed: Bool { stays ?? true }

    var fixed: RadioTour {
        var tour = self
        tour.stays = true
        return tour
    }

    /// Widget'taki süre düğmesine her basışta sıradaki süre gelir.
    private static let steps = [10, 30, 60, 180, 300, 600, 1800, 3600]

    var withNextDuration: RadioTour {
        var tour = self
        tour.seconds = Self.steps.first { $0 > seconds } ?? Self.steps[0]
        return tour
    }

    /// Widget'taki düğmeye her basışta: sabit, sıralı, karışık.
    var withNextMode: RadioTour {
        var tour = self
        (tour.stays, tour.isShuffled) = isFixed ? (false, false) : isShuffled ? (true, false) : (false, true)
        return tour
    }

    /// Düğmelerde tek bir metin olarak taşınır.
    var code: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }

    init(list: String, isShuffled: Bool, seconds: Int, stays: Bool) {
        self.list = list
        self.isShuffled = isShuffled
        self.seconds = seconds
        self.stays = stays
    }

    init?(code: String) {
        guard let data = Data(base64Encoded: code), let tour = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = tour
    }

    var shortDuration: String {
        switch seconds {
        case 3600...: "\(seconds / 3600) sa"
        case 60...: "\(seconds / 60) dk"
        default: "\(seconds) sn"
        }
    }

    static func title(of list: String) -> String? {
        switch list {
        case favorites: "Favori radyolarım"
        case turkey: "Türkiye'de çok dinlenenler"
        case world: "Bütün dünya"
        default: RadioGenre(rawValue: list)?.title
        }
    }
}

/// Uygulama açılırken oynatıcısını buraya bağlar. Widget'ın içinde boştur.
@MainActor
enum RadioRemote {
    static var toggle: (@MainActor (RadioStation) async -> Void)?
    static var toggleTour: (@MainActor (RadioTour) async -> Void)?
    static var changeTour: (@MainActor (RadioTour) async -> Void)?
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
