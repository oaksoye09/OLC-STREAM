import ImageIO
import StreamCore
import SwiftUI
import UIKit

/// Ana sayfanın görünümü. Ayarlar > Görünüm'den seçilir, satırların sırası ve gizlenenler hepsinde aynıdır.
enum HomeDesign: String, CaseIterable, Identifiable {
    case standard = "standart"
    case cover = "kapak"
    case board = "pano"
    case page = "sayfa"
    case strip = "serit"

    static let storageKey = "anaSayfaTasarimi"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: tr("Standart")
        case .cover: tr("Kapak")
        case .board: tr("Pano")
        case .page: tr("Sayfa")
        case .strip: tr("Şerit")
        }
    }

    var note: String {
        switch self {
        case .standard: tr("Şimdiki görünüm")
        case .cover: tr("Büyük afiş, sayfa onun renginde")
        case .board: tr("Her raf renkli bir kutu")
        case .page: tr("Her sayfada tek raf, büyük büyük")
        case .strip: tr("İnce raflar, dokunduğun büyür")
        }
    }

    /// Zemini hep koyu olan tasarımlarda yazılar açık renk kalır.
    var isDark: Bool { self == .cover || self == .page || self == .strip }

    /// Pano açık renklidir, telefonun gece moduna uymaz.
    var scheme: ColorScheme? { isDark ? .dark : self == .board ? .light : nil }
}

/// Ana sayfanın bir rafı, hangi tasarımla çizileceğinden bağımsız.
struct HomeBlock: Identifiable {
    let id: String
    let title: String
    var items: [MediaItem] = []
    var platforms: [Platform] = []
    /// Hesaplarda olmayabilir, sıra numarasıyla görünür.
    var titles: [TitleInfo] = []
    var accounts: [Source] = []
    /// Aşağı çekilince artar, hesaplar yeniden sorulur.
    var refreshes = 0
    /// Rafın tamamı. Yoksa `open` çağrılır.
    var page: HomeView.Page?
    var open: (@MainActor () -> Void)?

    var isGenre: Bool { id.hasPrefix(Self.genrePrefix) }
    var count: Int { items.count + platforms.count + titles.count + accounts.count }
    var isPosters: Bool { !titles.isEmpty || items.contains { $0.kind != .live } }
    /// Pano'da boydan boya duran afişli raf.
    var isWide: Bool { !isGenre && items.contains { $0.kind != .live } }

    static let genrePrefix = "tur-"
}

/// Afişin genel rengi. Üstüne beyaz yazı gelebilsin diye koyultulur.
enum PosterColor {
    static func find(at url: URL) async -> Color? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return await Task.detached(priority: .utility) { dark(data) }.value
    }

    private static func dark(_ data: Data) -> Color? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 40,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let isDrawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard isDrawn else { return nil }
        let color = UIColor(
            red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        // Siyah beyaz afişte renk uydurulmaz.
        let rich = saturation < 0.08 ? saturation : min(0.75, saturation * 1.5)
        return Color(hue: hue, saturation: rich, brightness: min(0.3, max(0.14, brightness * 0.6)))
    }
}
