import Testing

@testable import StreamCore

@Suite struct OffAirTests {
    @Test(arguments: [
        ["montana", "Bu kanalda şu an yayın yok", "Yayın başlayınca otomatik olarak açılacak."],
        ["Bu kanalda su an yayin yok"],
        ["BU KANALDA ŞU AN", "YAYIN YOK"],
        ["YAYINIMIZ BULUNMAMAKTADIR"],
        ["NO SIGNAL"],
        ["This channel is currently offline"],
    ])
    func noticeIsRecognised(_ lines: [String]) {
        #expect(OffAir.isNotice(lines))
    }

    @Test(arguments: [
        [], ["CANLI", "GS 2 - 1 FB", "76:12"], ["SON DAKİKA", "Meclis yarın toplanıyor"], ["Canlı yayın"],
        ["a1", "b2", "c3", "d4", "e5", "f6", "g7", "h8", "yayın yok"],
    ])
    func broadcastIsKept(_ lines: [String]) {
        #expect(!OffAir.isNotice(lines))
    }
}
