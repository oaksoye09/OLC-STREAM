import Foundation

/// Görüntünün ekrana nasıl yerleşeceği.
public enum PictureRatio: String, CaseIterable, Identifiable, Sendable {
    case automatic, fit, stretch, standard, wide, cinema

    /// "Otomatik" yayının kendi oranıdır, hiçbir yeri kesilmez.
    /// "Sığdır" ekranla görüntünün oranı en çok bu kadar farklıysa boşluk bırakmaz. Dik ekranda fark hep daha çoktur.
    private static let fittingLimit = 1.35

    public var id: Self { self }

    public var name: String {
        switch self {
        case .automatic: "Otomatik"
        case .fit: "Sığdır"
        case .stretch: "Uzat"
        case .standard: "4:3"
        case .wide: "16:9"
        case .cinema: "21:9"
        }
    }

    private var shape: Double? {
        switch self {
        case .automatic, .fit, .stretch: nil
        case .standard: 4.0 / 3
        case .wide: 16.0 / 9
        case .cinema: 21.0 / 9
        }
    }

    /// Ekrana sığdırılmış görüntünün enine ve boyuna kaç kat büyütüleceği.
    /// Oynatıcıların hepsi görüntüyü zaten sığdırarak çizer. Boyut bilinmiyorsa değişiklik yapılmaz.
    public func scale(video: CGSize, screen: CGSize) -> CGSize {
        guard video.width > 0, video.height > 0, screen.width > 0, screen.height > 0 else {
            return CGSize(width: 1, height: 1)
        }
        let current = Self.fitted(Double(video.width / video.height), in: screen)
        let across = Double(screen.width) / Double(current.width)
        let down = Double(screen.height) / Double(current.height)
        switch self {
        case .automatic: return CGSize(width: 1, height: 1)
        case .fit:
            let gap = max(across, down)
            guard gap <= Self.fittingLimit else { return CGSize(width: 1, height: 1) }
            // Farkın yarısı esnetilir, yarısı kenarlardan taşar: ne yüzler belirgin yayılır ne de çok yer kesilir.
            let half = gap.squareRoot()
            return CGSize(width: across * (across < down ? half : 1), height: down * (down < across ? half : 1))
        case .stretch: return CGSize(width: across, height: down)
        case .standard, .wide, .cinema:
            let target = Self.fitted(shape ?? 1, in: screen)
            return CGSize(
                width: Double(target.width) / Double(current.width),
                height: Double(target.height) / Double(current.height))
        }
    }

    /// Oranı bozmadan ekranı dolduran büyütme, taşan kenarlar kesilir.
    public static func filling(video: CGSize, screen: CGSize) -> CGSize {
        let gaps = PictureRatio.stretch.scale(video: video, screen: screen)
        let scale = max(gaps.width, gaps.height)
        return CGSize(width: scale, height: scale)
    }

    private static func fitted(_ shape: Double, in screen: CGSize) -> CGSize {
        let (width, height) = (Double(screen.width), Double(screen.height))
        return width / height > shape
            ? CGSize(width: height * shape, height: height) : CGSize(width: width, height: width / shape)
    }
}
