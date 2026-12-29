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
        if let station = RadioStation(code: station) { RadioRemote.toggle?(station) }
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

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await RadioRemote.toggleTour?(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds))
        return .result()
    }
}

/// Sıradaki radyoya hemen geçer, gezmeyi sürdürür.
struct SkipRadio: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Sıradaki radyo"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        RadioRemote.skip?()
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

    init() {}

    init(_ tour: RadioTour) {
        list = tour.list
        isShuffled = tour.isShuffled
        seconds = tour.seconds
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RadioRemote.changeTour?(RadioTour(list: list, isShuffled: isShuffled, seconds: seconds))
        return .result()
    }
}

struct RadioTour: Codable, Equatable, Sendable {
    static let favorites = "favoriler"
    static let turkey = "turkiye"
    static let world = "dunya"

    /// Yukarıdaki listelerden biri veya bir müzik türünün adı (`RadioGenre`).
    let list: String
    let isShuffled: Bool
    let seconds: Int

    /// Widget'taki süre düğmesine her basışta sıradaki süre gelir.
    private static let steps = [10, 30, 60, 180, 300, 600, 1800, 3600]

    var withNextDuration: RadioTour {
        RadioTour(list: list, isShuffled: isShuffled, seconds: Self.steps.first { $0 > seconds } ?? Self.steps[0])
    }

    var withOtherOrder: RadioTour { RadioTour(list: list, isShuffled: !isShuffled, seconds: seconds) }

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
    static var toggle: ((RadioStation) -> Void)?
    static var toggleTour: (@MainActor (RadioTour) async -> Void)?
    static var changeTour: ((RadioTour) -> Void)?
    static var skip: (() -> Void)?
}

extension RadioStation {
    /// Widget uygulamanın kayıtlarını okuyamaz, bu yüzden radyo bütün bilgisiyle tek bir metinde taşınır.
    var code: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }

    init?(code: String) {
        guard let data = Data(base64Encoded: code), let station = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = station
    }
}
