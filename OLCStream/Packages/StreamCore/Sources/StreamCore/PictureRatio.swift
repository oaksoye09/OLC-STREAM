import Foundation

/// Görüntünün ekrana nasıl yerleşeceği.
public enum PictureRatio: String, CaseIterable, Identifiable, Sendable {
    case automatic, fit, fill, stretch, standard, wide, cinema

    /// "Otomatik" görüntünün en çok bu kadarını kırparak ekranı doldurur. Dik ekranda kırpma hep daha çoktur, görüntü sığdırılır.
    /// Canlı yayında skor ve kanal logosu kenarda durur, az kırpılır. Film ve dizide 16:9 görüntü yatay iPhone'u doldurur.
    private static func allowedCrop(isFilm: Bool) -> Double { isFilm ? 0.2 : 0.1 }

    public var id: Self { self }

    public var name: String {
        switch self {
        case .automatic: "Otomatik"
        case .fit: "Sığdır"
        case .fill: "Tam ekran"
        case .stretch: "Uzat"
        case .standard: "4:3"
        case .wide: "16:9"
        case .cinema: "21:9"
        }
    }

    private var shape: Double? {
        switch self {
        case .automatic, .fit, .fill, .stretch: nil
        case .standard: 4.0 / 3
        case .wide: 16.0 / 9
        case .cinema: 21.0 / 9
        }
    }

    /// Ekrana sığdırılmış görüntünün enine ve boyuna kaç kat büyütüleceği.
    /// Oynatıcıların hepsi görüntüyü zaten sığdırarak çizer. Boyut bilinmiyorsa değişiklik yapılmaz.
    public func scale(video: CGSize, screen: CGSize, isFilm: Bool = false) -> CGSize {
        guard video.width > 0, video.height > 0, screen.width > 0, screen.height > 0 else {
            return CGSize(width: 1, height: 1)
        }
        let current = Self.fitted(Double(video.width / video.height), in: screen)
        let across = Double(screen.width) / Double(current.width)
        let down = Double(screen.height) / Double(current.height)
        switch self {
        case .automatic:
            let full = max(across, down)
            return 1 - 1 / full <= Self.allowedCrop(isFilm: isFilm) ? CGSize(width: full, height: full) : CGSize(width: 1, height: 1)
        case .fit: return CGSize(width: 1, height: 1)
        case .fill: return CGSize(width: max(across, down), height: max(across, down))
        case .stretch: return CGSize(width: across, height: down)
        case .standard, .wide, .cinema:
            let target = Self.fitted(shape ?? 1, in: screen)
            return CGSize(
                width: Double(target.width) / Double(current.width),
                height: Double(target.height) / Double(current.height))
        }
    }

    private static func fitted(_ shape: Double, in screen: CGSize) -> CGSize {
        let (width, height) = (Double(screen.width), Double(screen.height))
        return width / height > shape
            ? CGSize(width: height * shape, height: height) : CGSize(width: width, height: width / shape)
    }
}
