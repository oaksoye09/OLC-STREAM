import MediaPlayer
import StreamCore
import UIKit

/// Kilit ekranında oynayanın yanındaki resim.
@MainActor
enum LockScreenArtwork {
    nonisolated(unsafe) private static let cache = NSCache<NSURL, UIImage>()
    /// Aynı resimlerin inen halleri. Radyo widget'ı da bunları kullanır, böylece ikisinde aynı resim görünür.
    nonisolated(unsafe) private static let downloads: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 20_000_000
        return cache
    }()

    static func downloaded(_ url: URL) -> Data? { downloads.object(forKey: url as NSURL) as Data? }

    private static func keep(_ image: UIImage, _ data: Data, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
        downloads.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
    }

    /// Resim inene kadar veya hiç yokken uygulamanın seçilen simgesi görünür.
    static func ready(for url: URL?) -> MPMediaItemArtwork? {
        guard let image = url.flatMap({ cache.object(forKey: $0 as NSURL) }) ?? UIImage(named: AppColor.icon.picture) else {
            return nil
        }
        return mediaItem(for: image)
    }

    /// Radyo: kendi logosu inene kadar uygulamanın simgesi görünür; logo hiç yoksa simgesi kalır.
    static func mediaItem(for image: UIImage) -> MPMediaItemArtwork {
        // iPhone resmi arka planda ister.
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }


    /// Resim yeni indiyse `true` döner.
    static func load(_ url: URL?) async -> Bool {
        guard let url, cache.object(forKey: url as NSURL) == nil,
            let data = try? await URLSession.shared.data(from: url).0, let image = UIImage(data: data)
        else { return false }
        keep(image, data, for: url)
        return true
    }
}

extension LockScreenArtwork {
    /// Radyo logosu indiriliyorsa ikinci istek yapılmaz.
    private static var loadingStation = Set<URL>()

    /// Radyo logosunu kilit ekranı resmi olarak indirir; indiydse true döner.
    static func loadRadio(_ station: RadioStation) async -> Bool {
        guard let logo = station.logo, cache.object(forKey: logo as NSURL) == nil,
            loadingStation.insert(logo).inserted
        else { return false }
        defer { loadingStation.remove(logo) }
        guard let data = try? await URLSession.shared.data(from: logo).0, let image = UIImage(data: data) else { return false }
        keep(image, data, for: logo)
        return true
    }
}
