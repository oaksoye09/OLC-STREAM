import Testing

@testable import StreamCore

@Suite struct OffAirTests {
    @Test func findsNoticesAboutTheChannelOrAccount() {
        #expect(OffAir.isNotice(["Şu anda yayın bulunmuyor"]))
        #expect(OffAir.isNotice(["Bu kanalda yayın yapılmıyor"]))
        #expect(OffAir.isNotice(["Your subscription has expired"]))
        #expect(OffAir.isNotice(["Too many connections"]))
        #expect(OffAir.isNotice([
            "E-752", "Yayın şu anda kapalı", "Bu kanalda şu anda yayın yok. Birkaç dakika sonra tekrar deneyin ya da başka bir", "kanal seçin.", "WEB Sitemiz",
        ]))
        #expect(!OffAir.isNotice(["Canlı yayın", "Bağlantı: Ankara"]))
    }

    @Test func findsTheLoopShownBetweenMatches() {
        let loop = OffAir.filler(["beIN SPORTS", "beIN", "SPORTS", "beinsports.com.tr"])
        let logo = OffAir.filler(["beIN SPORTS"])
        let match = OffAir.filler(["beIN SPORTS", "GS 2 - 1 FB", "76:12"])
        #expect(OffAir.isFiller([match, loop, loop, logo, loop]))
        #expect(!OffAir.isFiller([loop, loop, loop]))
        #expect(!OffAir.isFiller([logo, logo, logo, logo]))
        #expect(!OffAir.isFiller([loop, loop, match, loop]))
        #expect(OffAir.filler([]) == .none)
    }

    @Test func tellsStillPicturesFromMovingOnes() {
        let card = [UInt8](repeating: 40, count: 576)
        var noisy = card
        noisy[3] = 43
        var moving = card
        for index in 0..<40 { moving[index] = 90 }
        #expect(OffAir.isStill([card, noisy, card, card]))
        #expect(!OffAir.isStill([card, noisy, card]))
        #expect(!OffAir.isStill([card, card, moving, card]))
        #expect(!OffAir.isStill([]))
        #expect(OffAir.isBlack([0, 16, 20]))
        #expect(!OffAir.isBlack([0, 16, 90]))
        #expect(!OffAir.isBlack([]))
    }

    @Test(arguments: [
        ["montana", "Bu kanalda şu an yayın yok", "Yayın başlayınca otomatik olarak açılacak."],
        ["Bu kanalda su an yayin yok"],
        ["BU KANALDA ŞU AN", "YAYIN YOK"],
        ["YAYINIMIZ BULUNMAMAKTADIR"],
        ["NO SIGNAL"],
        [
            "E-752", "Yayın şu anda kapalı", "Bu kanalda şu anda yayın yok. Birkaç dakika sonra tekrar deneyin ya da başka bir", "kanal seçin.",
            "SCAN ME", "WEB Sitemiz", "https://example.com", "Destek", "7/24", "QR",
        ],
        ["This channel is currently offline"],
        [
            "ARES", "PLAYER", "YAYIN BEKLEMEDE", "YAYIN DURUMU", "NE YAPABİLİRİM?", "1", "Birkaç dakika sonra tekrar", "Bu kanal şu an", "deneyin",
            "Kesintiler genellikle kısa sürer.", "yayında değil", "2", "Listeden başka bir kanal seçin", "Kanal listenize geri dönün.",
            "Yayında geçici bir kesinti var. Biraz sonra tekrar", "3", "Sorun sürerse bize yazın", "deneyebilir ya da başka bir kanal seçebilirsiniz.",
            "example.com", "EN", "This channel is temporarily unavailable.", "ARESPLAYER",
        ],
        ["Bu kanal şu an", "yayında değil"],
        [
            "Önemli Uyarı", "DOLANDIRILMAYIN!", "Bize ulaşmak isterken, internette ÖRNEK IPTV markamızı kullanarak",
            "sizden para talep edecek dolandırıcılara karşı dikkatli olun.", "Her \"Örnek IPTV\" yazan web sitesini bizimle karıştırmayın.",
            "Bize aşağıdaki bağlantıdan ulaşabilirsiniz!", "https://example.com/ornek",
        ],
        ["ÖRNEK IPTV", "DUYURU", "WhatsApp destek hattımız değişti"],
        ["beIN CONNECT", "Bu kanal", "Sadece Maç Saati", "Aktiftir"],
    ])
    func noticeIsRecognised(_ lines: [String]) {
        #expect(OffAir.isNotice(lines))
    }

    @Test(arguments: [
        [], ["CANLI", "GS 2 - 1 FB", "76:12"], ["SON DAKİKA", "Meclis yarın toplanıyor"], ["Canlı yayın"],
        ["SON DAKİKA", "Kaçak IPTV operasyonu", "12 ilde dolandırıcılık baskını"], ["Meteorolojiden uyarı", "Kuvvetli yağış bekleniyor"],
        ["SON DAKİKA", "Bakan açıkladı"] + (1...16).map { "Haber başlığı satırı \($0)" },
        ["a1", "b2", "c3", "d4", "e5", "f6", "g7", "h8", "yayın yok"],
    ])
    func broadcastIsKept(_ lines: [String]) {
        #expect(!OffAir.isNotice(lines))
    }
}
