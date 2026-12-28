import AppIntents
import Foundation
import StreamCore

/// Film ve dizi widget'larında "Widget'ı Düzenle" ile açılan seçim.
/// Uygulama da okur: bir tür seçildiyse o türün yapımlarını widget'a verir.
struct TitleChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Film ve dizi"

    @Parameter(title: "Tür")
    var genre: GenreEntity?

    @Parameter(title: "Sıra", default: .newest)
    var order: TitleOrder

    @Parameter(title: "Değişme süresi", default: .m2)
    var pace: TitlePace

    /// Uygulamanın verdiği listenin adı.
    static func key(kind: String, genre: String) -> String { "\(kind).\(genre)" }
}

enum TitleOrder: String, AppEnum {
    case newest, shuffled

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sıra"
    static let caseDisplayRepresentations: [TitleOrder: DisplayRepresentation] = [
        .newest: "Yeniden eskiye",
        .shuffled: "Karışık",
    ]
}

/// Daha kısası denenebilir ama iPhone widget'ların yenilenmesini sınırlar.
enum TitlePace: String, AppEnum {
    case m1, m2, m5, m15, m30, h1

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Süre"
    static let caseDisplayRepresentations: [TitlePace: DisplayRepresentation] = [
        .m1: "1 dakika", .m2: "2 dakika", .m5: "5 dakika", .m15: "15 dakika", .m30: "30 dakika", .h1: "1 saat",
    ]

    var seconds: Double {
        switch self {
        case .m1: 60
        case .m2: 120
        case .m5: 300
        case .m15: 900
        case .m30: 1800
        case .h1: 3600
        }
    }
}

struct GenreEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tür"
    static let defaultQuery = GenreQuery()

    let id: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct GenreQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [GenreEntity] {
        ids.filter { Genre(rawValue: $0) != nil }.map(GenreEntity.init)
    }

    func suggestedEntities() async throws -> [GenreEntity] { Genre.allCases.map { GenreEntity(id: $0.rawValue) } }
}
