import Foundation

/// Kullanıcının üye olduğu platformlara kısayol. Hesap bilgisi istenmez, platformun resmi
/// sitesi uygulama içi Safari'de açılır. Oraya yazılanları Olc Stream göremez.
struct StreamingService: Identifiable, Hashable {
    let id: String
    let name: String
    let page: URL

    private init(_ id: String, _ name: String, _ page: String) {
        self.id = id
        self.name = name
        self.page = URL(string: page)!
    }

    // Sitelerin açık olduğu 28 Aralık 2026'da kontrol edildi.
    static let all = [
        StreamingService("netflix", "Netflix", "https://www.netflix.com/browse"),
        StreamingService("prime", "Prime Video", "https://www.primevideo.com/"),
        StreamingService("disney", "Disney+", "https://www.disneyplus.com/browse/home"),
        StreamingService("hbomax", "HBO Max", "https://play.hbomax.com/"),
        StreamingService("tabii", "tabii", "https://www.tabii.com/tr"),
        StreamingService("exxen", "Exxen", "https://www.exxen.com/tr"),
        StreamingService("gain", "GAİN", "https://www.gain.tv/"),
        StreamingService("tod", "TOD", "https://www.todtv.com.tr/"),
        StreamingService("mubi", "MUBI", "https://mubi.com/tr/tr"),
        StreamingService("appletv", "Apple TV", "https://tv.apple.com/tr"),
        StreamingService("tvplus", "TV+", "https://tvplus.com.tr/"),
        StreamingService("dsmartgo", "D-Smart GO", "https://www.dsmartgo.com.tr/"),
        StreamingService("tivibu", "Tivibu", "https://www.tivibu.com.tr/"),
        StreamingService("ssport", "S Sport Plus", "https://www.ssportplus.com/"),
        StreamingService("crunchyroll", "Crunchyroll", "https://www.crunchyroll.com/tr"),
    ]
}
