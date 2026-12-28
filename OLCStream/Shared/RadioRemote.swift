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

/// Uygulama açılırken oynatıcısını buraya bağlar. Widget'ın içinde boştur.
@MainActor
enum RadioRemote {
    static var toggle: ((RadioStation) -> Void)?
}

extension RadioStation {
    /// Widget uygulamanın kayıtlarını okuyamaz, bu yüzden radyo bütün bilgisiyle tek bir metinde taşınır.
    var code: String? { (try? JSONEncoder().encode(self))?.base64EncodedString() }

    init?(code: String) {
        guard let data = Data(base64Encoded: code), let station = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = station
    }
}
