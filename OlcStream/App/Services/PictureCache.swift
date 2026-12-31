import Foundation

/// Afişler, logolar ve kapaklar `URLSession.shared` ile iner. iPhone'un kendi deposu birkaç afişte dolar:
/// eskiler silinip yeniden iner, telefona sürekli yazılır ve telefon ısınır. Yeri büyük olunca resim bir kez yazılır.
enum PictureCache {
    static func apply() {
        URLCache.shared = URLCache(memoryCapacity: 64_000_000, diskCapacity: 300_000_000)
    }

    /// Her seferinde yenisi gereken istekler, örneğin yol kameraları. Hiçbir yere yazılmaz.
    static let unsaved: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        return URLSession(configuration: settings)
    }()
}
