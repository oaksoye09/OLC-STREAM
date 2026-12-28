import MediaPlayer

/// Kilit ekranında oynayanın yanındaki resim.
@MainActor
enum LockScreenArtwork {
    private static let cache = NSCache<NSURL, UIImage>()

    /// Resim inene kadar veya hiç yokken uygulamanın seçilen simgesi görünür.
    static func ready(for url: URL?) -> MPMediaItemArtwork? {
        guard let image = url.flatMap({ cache.object(forKey: $0 as NSURL) }) ?? UIImage(named: AppColor.icon.picture) else {
            return nil
        }
        // iPhone resmi arka planda ister.
        return MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    /// Resim yeni indiyse `true` döner.
    static func load(_ url: URL?) async -> Bool {
        guard let url, cache.object(forKey: url as NSURL) == nil,
            let data = try? await URLSession.shared.data(from: url).0, let image = UIImage(data: data)
        else { return false }
        cache.setObject(image, forKey: url as NSURL)
        return true
    }
}
