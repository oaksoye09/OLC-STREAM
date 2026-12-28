import Foundation

/// Canlı TV ayarlarının saklandığı anahtarlar ve varsayılanları.
enum LiveSettings {
    static let opening = "canliAcilis"
    static let startsChannel = "otomatikBaslat"
    static let opensFast = "hizliAcilis"
    static let hidesFirstFrames = "temizAcilis"
    static let format = "yayinBicimi"
    static let lastCategory = "sonKategori"
    static let refreshHours = "yenilemeSaati"

    static let defaultRefreshHours = 3

    static func isOn(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
}

/// Canlı sekmesi ilk açıldığında gidilecek yer.
enum LiveOpening: String, CaseIterable, Identifiable {
    case home
    case lastCategory
    case lastChannel
    case favorites

    var id: Self { self }

    var name: String {
        switch self {
        case .home: "Ana ekran"
        case .lastCategory: "Son kategori"
        case .lastChannel: "Son izlenen kanal"
        case .favorites: "Favori kanallar"
        }
    }
}

/// Xtream kanallarının gömülü oynatıcılarla önce hangi biçimde istendiği.
enum LiveFormat: String, CaseIterable, Identifiable {
    case transportStream
    case hls

    var id: Self { self }

    var name: String {
        switch self {
        case .transportStream: "MPEG-TS (.ts)"
        case .hls: "HLS (.m3u8)"
        }
    }
}
