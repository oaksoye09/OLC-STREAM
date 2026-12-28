import Foundation

/// Yalnızca kendi resmi sayfasında izlenebilen yayınlar.
/// Sayfa olduğu gibi açılır, yayın adresi ayıklanmaz ve reklamlara dokunulmaz.
struct FreeChannel: Identifiable, Hashable {
    var id: URL { page }
    let name: String
    let page: URL

    init(_ name: String, _ page: String) {
        self.name = name
        self.page = URL(string: page)!
    }

    /// Resmi YouTube canlı yayını bulunamayanlar.
    static let onlyOnSite = [
        FreeChannel("TRT 1", "https://www.tabii.com/tr/watch/live/trt1"),
        FreeChannel("TV8", "https://www.tv8.com.tr/canli-yayin"),
        FreeChannel("Kanal 7", "https://www.kanal7.com/canli-izle"),
        FreeChannel("Beyaz TV", "https://m.beyaztv.com.tr/canli-yayin/"),
        FreeChannel("360", "https://www.tv360.com.tr/canli-yayin"),
        FreeChannel("TRT 2", "https://www.tabii.com/tr/watch/live/trt2"),
        FreeChannel("TRT Spor", "https://www.tabii.com/tr/watch/live/trtspor"),
        FreeChannel("TRT Belgesel", "https://www.tabii.com/tr/watch/live/trtbelgesel"),
        FreeChannel("Halk TV", "https://halktv.com.tr/canli-yayin"),
        FreeChannel("Kral Pop", "https://www.kralmuzik.com.tr/tv/kral-pop-tv"),
        FreeChannel("puhutv", "https://puhutv.com/"),
        FreeChannel("tabii", "https://www.tabii.com/tr"),
    ]

    /// Belediyelerin herkese açık şehir kamerası sayfaları. 81 ilin belediye sitesi 28 Aralık 2026'da tarandı.
    static let cityCameras = [
        FreeChannel("Afyonkarahisar", "https://www.afyon.bel.tr/sehir-kameralari"),
        FreeChannel("Denizli, kayak merkezi", "https://www.denizli.bel.tr/hizli-erisim/sehir-kameralari#dbbBozdag"),
        FreeChannel("Denizli, teleferik", "https://www.denizli.bel.tr/hizli-erisim/sehir-kameralari#dbbTeleferik"),
        // Bu sayfalarda önce kamera seçilir.
        FreeChannel("Diyarbakır, kamera seç", "https://www.diyarbakir.bel.tr/canli/"),
        FreeChannel("İstanbul, kamera seç", "https://istanbuluseyret.ibb.gov.tr/"),
        FreeChannel("Niğde, kamera seç", "https://www.nigde.bel.tr/seyret-nigde"),
        FreeChannel("Trabzon, kamera seç", "https://www.trabzon.bel.tr/Web/SehirKameralari"),
    ]
}
