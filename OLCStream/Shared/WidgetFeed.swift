import Foundation
import StreamCore
import UIKit

/// Uygulamanın widget'lara verdiği içerik. Feather ile yüklenen uygulamada ortak klasör olmadığı için
/// widget bunu uygulama açıkken telefonun içinden (127.0.0.1) okur ve kendine saklar.
/// Aynı adresi başka uygulamalar da okuyabilir: yayın adresi, hesap bilgisi ve konum buraya konmaz.
struct WidgetFeed: Codable, Sendable {
    struct Title: Codable, Identifiable, Sendable {
        let id: String
        let name: String
        let source: String?
        let link: URL?
        /// İzlenen kısmın oranı.
        var progress: Double?
        var picture: Data?
    }

    struct Playing: Codable, Sendable {
        let station: RadioStation
        let song: String?
        let artist: String?
        var isOn: Bool
        var picture: Data?
    }

    /// Takip edilen bir maç veya programın yayını.
    struct Airing: Codable, Identifiable, Sendable {
        let id: String
        let title: String
        let channel: String
        let start: Date
        let end: Date
        let link: URL?
    }

    var movies: [Title] = []
    var series: [Title] = []
    var watching: [Title] = []
    var playing: Playing?
    /// Eski sürümden kalan kayıtta bulunmadıkları için boş olabilirler.
    var picks: [Title]?
    var airings: [Airing]?
    /// Widget ayarında seçilen türlerin yapımları.
    var genres: [String: [Title]]?

    static let port: UInt16 = 47_811
}

enum WidgetPicture {
    /// Resimler widget'ın küçük bellek sınırına sığsın diye küçültülür.
    static func load(_ url: URL, width: CGFloat = 240) async -> Data? {
        guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data), image.size.width > 0
        else { return nil }
        let scale = min(1, width / image.size.width)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return await image.byPreparingThumbnail(ofSize: size)?.jpegData(compressionQuality: 0.8)
    }
}
