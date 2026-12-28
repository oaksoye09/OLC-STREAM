import Foundation

/// Yayıncının kendi alan adından, şifresiz ve anahtarsız verdiği televizyon yayını.
struct OpenChannel: Identifiable, Hashable {
    var id: URL { stream }
    let name: String
    let stream: URL

    init(_ name: String, _ stream: String) {
        self.name = name
        self.stream = URL(string: stream)!
    }
}

/// Yayınlar 28 Aralık 2026'da tek tek denendi. TRT Belgesel, TRT Genç ve TRT Spor yalnızca Türkiye'den açılır.
/// Bir yayıncı adresini kapatır veya anahtar isterse kanal listeden çıkarılır, engel aşılmaz.
enum OpenChannelGroup: String, CaseIterable, Hashable, Identifiable {
    case turkey = "Türkiye"
    case world = "Dünya"

    var id: Self { self }

    var channels: [OpenChannel] {
        switch self {
        case .turkey: Self.turkish
        case .world: Self.foreign
        }
    }

    private static let turkish = [
        OpenChannel("TRT Haber", "https://tv-trthaber.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Spor", "https://tv-trtspor1.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Belgesel", "https://tv-trtbelgesel.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Müzik", "https://tv-trtmuzik.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Çocuk", "https://tv-trtcocuk.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Diyanet Çocuk", "https://tv-trtdiyanetcocuk.medya.trt.com.tr/master_720.m3u8"),
        OpenChannel("TRT Genç", "https://tv-trtgenc.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Türk", "https://tv-trtturk.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Avaz", "https://tv-trtavaz.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TRT Kurdî", "https://tv-trtkurdi.medya.trt.com.tr/master.m3u8"),
        OpenChannel("TBMM TV", "https://meclistv-live.ercdn.net/meclistv/meclistv.m3u8"),
        OpenChannel("TGRT Haber", "https://canli.tgrthaber.com/tgrt.m3u8"),
        OpenChannel("Ekotürk", "https://cdn.ekoturk.net/hls/master.m3u8"),
        OpenChannel("İlke TV", "https://stream.ilketv.com.tr/hls/ilkecanli.m3u8"),
        OpenChannel("Yol TV", "https://live.yoltv.com/hls/stream.m3u8"),
        OpenChannel("4U TV", "https://hls.4utv.live/hls/stream.m3u8"),
        OpenChannel("Edessa TV · Şanlıurfa", "https://canli.edessatv.com/hls/stream.m3u8"),
        OpenChannel("Sercem TV", "https://canli.sercemtv.com.tr/hls/0/stream.m3u8"),
        OpenChannel("TV 42 · Konya", "https://canliyayin.tv42.com.tr/memfs/0c8c4bc7-550a-4239-8e3d-6f4d768391bb.m3u8"),
        OpenChannel("Zarok TV", "https://zindikurmanci.zaroktv.com.tr/hls/stream.m3u8"),
    ]

    private static let foreign = [
        OpenChannel("Al Jazeera English", "https://live-hls-apps-aje-fa.getaj.net/AJE/index.m3u8"),
        OpenChannel("Al Jazeera Arapça", "https://live-hls-apps-aja-fa.getaj.net/AJA/01.m3u8"),
        OpenChannel("ABC News Live · ABD", "https://abcnews-livestreams.akamaized.net/out/v1/42a9b78d0a1f4b6599bbdfb1ae512bc4/abcn-live-01-cmaf-manifest/abcn-live-01-index.m3u8"),
        OpenChannel("ABC News · Avustralya", "https://abc-news-dmd-streams-1.akamaized.net/out/v1/701126012d044971b3fa89406a440133/index.m3u8"),
        OpenChannel("Arirang · Güney Kore", "https://amdlive-ch01-ctnd-com.akamaized.net/arirang_1ch/smil:arirang_1ch.smil/playlist.m3u8"),
        OpenChannel("Bloomberg TV Europe", "https://bloomberg.com/media-manifest/streams/eu.m3u8"),
        OpenChannel("CGTN · Çin", "https://english-livetx.cgtn.com/hls/yypdyyctzb_hd.m3u8"),
        OpenChannel("DW English · Almanya", "https://dwamdstream102.akamaized.net/hls/live/2015525/dwstream102/index.m3u8"),
        OpenChannel("tagesschau24 · Almanya", "https://tagesschau.akamaized.net/hls/live/2020115/tagesschau/tagesschau_1/master.m3u8"),
        OpenChannel("France 24 English", "https://live.france24.com/hls/live/2037218-b/F24_EN_HI_HLS/master_5000.m3u8"),
        OpenChannel("France 24 Français", "https://live.france24.com/hls/live/2037179-b/F24_FR_HI_HLS/master_5000.m3u8"),
        OpenChannel("NHK World · Japonya", "https://media-tyo.hls.nhkworld.jp/hls/w/live/master.m3u8"),
        OpenChannel("Sky News Arabia", "https://live-stream.skynewsarabia.com/c-horizontal-channel/horizontal-stream/index.m3u8"),
    ]
}
