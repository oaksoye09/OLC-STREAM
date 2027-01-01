import Foundation
import ImageIO
import StreamCore
import UIKit

/// Uygulamanın widget'lara verdiği içerik. Feather ile yüklenen uygulamada ortak klasör olmadığı için
/// widget bunu uygulama açıkken telefonun içinden (127.0.0.1) okur ve kendine saklar.
/// Aynı adresi başka uygulamalar da okuyabilir: yayın adresi, hesap bilgisi ve konum buraya konmaz.
struct WidgetFeed: Codable, Sendable {
    /// Uygulamanın bulunulan yer için gösterdiği hava. Yerin adı ve konumu yazılmaz.
    struct AppWeather: Codable, Sendable {
        let weather: Weather
        let date: Date
    }

    static let weatherPath = "/hava"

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
        /// Tek radyolu widget'ın başlattığı radyo. İleri düğmesiyle başkasına geçilse de o widget çalanı gösterir.
        var startedBy: String?
        /// Radyolar kendiliğinden geçiyor. Eski kayıtlarda boştur.
        var isMoving: Bool?
        /// Geçişler sürerken bu radyoda kalındı.
        var isPinned: Bool?
        /// Çalan radyo bir widget listesindense o liste. Uygulamadaki kartlardan açıldıysa boştur.
        var list: String?
        /// Kendiliğinden geçerken sıradaki radyolar. Widget onlara vakti gelince haber beklemeden geçer.
        var next: [Next]?
    }

    struct Next: Codable, Sendable {
        let station: RadioStation
        let start: Date
        var picture: Data?
    }

    var movies: [Title] = []
    var series: [Title] = []
    var watching: [Title] = []
    var playing: Playing?
    /// Eski sürümden kalan kayıtta bulunmadıkları için boş olabilirler.
    var picks: [Title]?
    /// Favori takımlar.
    var teams: [SportsTeam]?
    /// Favori ve son izlenen kanallar.
    var channels: [Title]?
    /// Widget ayarında seçilen türlerin yapımları.
    var genres: [String: [Title]]?
    /// Widget, "Widget'ı Düzenle"de değişen radyo seçimini isteğinde bu adla bildirir.
    static let choiceKey = "secim"
    /// Radyo widget'ı yalnızca çalanı okur, film afişlerini beklemez.
    static let radioPath = "/radyo"

    static let port: UInt16 = 47_811
}

enum WidgetPicture {
    /// Resimler widget'ın küçük bellek sınırına sığsın diye küçültülür.
    static func load(_ url: URL, width: CGFloat = 240, timeout: TimeInterval = 8) async -> Data? {
        // Yanıt vermeyen logo sunucusu widget'ı bekletmesin.
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: timeout)) else { return nil }
        return shrink(data, width: width)
    }

    /// UIKit'in küçültmesi uygulama arka plandayken sonuç vermeyebilir, bu yüzden ImageIO kullanılır.
    static func shrink(_ data: Data, width: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let sizes = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let fullWidth = sizes[kCGImagePropertyPixelWidth] as? CGFloat, let fullHeight = sizes[kCGImagePropertyPixelHeight] as? CGFloat,
            fullWidth > 0, fullHeight > 0
        else { return nil }
        // Sınır uzun kenar içindir, istenen ise genişliktir.
        let longest = min(1, width / fullWidth) * max(fullWidth, fullHeight)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(longest.rounded(.up)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // Saydam logo JPEG'de siyah zemin alırdı.
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        return hasAlpha ? UIImage(cgImage: image).pngData() : UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
    }
}
