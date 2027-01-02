import Foundation
import StreamCore

/// Canlı TV ayarlarının saklandığı anahtarlar ve varsayılanları.
enum LiveSettings {
    static let opening = "canliAcilis"
    static let startsChannel = "otomatikBaslat"
    static let opensFast = "hizliAcilis"
    static let hidesFirstFrames = "temizAcilis"
    static let format = "yayinBicimi"
    static let lastCategory = "sonKategori"
    static let refreshHours = "yenilemeSaati"
    /// "Elle": listeler kendiliğinden yenilenmez.
    static let manualRefresh = -1
    static let buffer = "tamponSaniyesi"
    static let controlSeconds = "bilgiSuresi"
    static let floating = "kucukPencereKendiliginden"
    /// Ana ekrana dönünce video küçük pencerede sürsün mü.
    static var floatsByItself: Bool { UserDefaults.standard.object(forKey: floating) as? Bool ?? true }
    static let defaultControlSeconds = 2
    static var chosenControlSeconds: Int { UserDefaults.standard.object(forKey: controlSeconds) as? Int ?? defaultControlSeconds }
    static let skip = "atlamaSuresi"
    static let defaultSkip = 10
    /// Yayın akışının saati, sunucunun saati yanlışsa saat olarak kaydırılır.
    static let guideShift = "yayinAkisiKaydirma"
    static let decoder = "kodCozucu"
    static let background = "kilitliykenSes"
    /// Ekran kilitlenince veya uygulamadan çıkınca videonun sesi sürsün mü.
    static var playsInBackground: Bool { isOn(background, default: true) }

    /// Kanal açılmadan önce biriktirilecek saniye. Sıfır, uygulama kendisi ayarlar demektir.
    static var bufferSeconds: Int { UserDefaults.standard.integer(forKey: buffer) }
    static let deinterlacing = "taraklanma"

    static let infoStyle = "bilgiCubugu"
    static let guideColor = "yayinAkisiRengi"
    static let mutedSubtitles = "sessizdeAltyazi"
    static let skipButton = "jenerikDugmesi"
    static let nextButton = "sonrakiBolumDugmesi"
    static let recap = "oncekiBolumlerde"
    static let genres = "turlerMenusu"
    static let buttonPlace = "oynaticiDugmeleri"

    static let defaultRefreshHours = 3

    static func isOn(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
}

/// Film ve dizide oynatma düğmelerinin yeri.
enum PlayerButtonPlace: String, CaseIterable, Identifiable {
    case screen
    case bar

    var id: Self { self }

    var name: String { self == .screen ? tr("Ekranda") : tr("Bilgi Barında") }
}

/// Yayının ne kadar biriktirilip oynatılacağı. Çok biriktirmek geç açar ama az dondurur.
enum PlaybackStability: String, CaseIterable, Identifiable {
    case low
    case normal
    case high
    case highest

    var id: Self { self }

    var name: String {
        switch self {
        case .low: tr("Düşük gecikme")
        case .normal: tr("Normal")
        case .high: tr("Yüksek")
        case .highest: tr("En yüksek")
        }
    }

    var buffer: Int {
        switch self {
        case .low, .normal: 0
        case .high: 10
        case .highest: 30
        }
    }

    /// Eski sürümde saniye seçilmiş olabilir, en yakın seçenek gösterilir.
    init(buffer: Int, opensFast: Bool) {
        self = buffer >= 20 ? .highest : buffer >= 10 ? .high : buffer > 0 || !opensFast ? .normal : .low
    }

    /// Film sardırınca da yeniden birikir, bu yüzden uzun süre beklenmez.
    static var filmBuffer: Int { min(LiveSettings.bufferSeconds, 10) }
}

/// Canlı sekmesi ilk açıldığında gidilecek yer.
enum LiveOpening: String, CaseIterable, Identifiable {
    case home
    case lastCategory
    case firstCategory
    case lastChannel
    case favorites

    var id: Self { self }

    var name: String {
        switch self {
        case .home: tr("Ana ekran")
        case .lastCategory: tr("Son kategori")
        case .firstCategory: tr("İlk kategori")
        case .lastChannel: tr("Son izlenen kanal")
        case .favorites: tr("Favori kanallar")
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
        case .transportStream: tr("MPEG-TS (.ts) — Varsayılan")
        case .hls: "HLS (.m3u8)"
        }
    }
}

/// Görüntüyü telefonun video çipi mi yoksa işlemcisi mi çözsün.
enum VideoDecoder: String, CaseIterable, Identifiable {
    case automatic
    case hardware
    case software

    var id: Self { self }

    var name: String {
        switch self {
        case .automatic: tr("Otomatik (Önerilen)")
        case .hardware: tr("Donanım (VideoToolbox)")
        case .software: tr("Yazılım (FFmpeg)")
        }
    }

    static var current: Self {
        UserDefaults.standard.string(forKey: LiveSettings.decoder).flatMap(Self.init) ?? .automatic
    }
}

/// 1080i yayınlarda hareketli yerlerde görülen tarak çizgilerinin giderilmesi.
enum Deinterlacing: String, CaseIterable, Identifiable {
    case off
    /// Yalnızca kendini taramalı diye bildiren yayında.
    case automatic
    /// Bildirmese de uygulanır, her yarım kareden bir kare çıkar.
    case yadif
    /// Bildirmese de uygulanır, kare sayısı değişmez.
    case standard = "light"

    var id: Self { self }

    var name: String {
        switch self {
        case .off: tr("Kapalı")
        case .automatic: tr("Otomatik (yalnızca interlaced yayında)")
        case .yadif: tr("Yadif (Yüksek Kalite, 2x)")
        case .standard: tr("Standart (Hafif)")
        }
    }

    static var current: Self {
        UserDefaults.standard.string(forKey: LiveSettings.deinterlacing).flatMap(Self.init) ?? .automatic
    }
}
