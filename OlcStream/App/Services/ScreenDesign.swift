import StreamCore
import SwiftUI

/// Canlı TV, Film ve Dizi ekranlarının görünümü. Ayarlar > Görünüm'den seçilir.
enum ScreenDesign: String, CaseIterable, Identifiable {
    case standard = "standart"
    case stage = "sahne"
    case magazine = "dergi"
    case time = "zaman"
    case desk = "masa"
    case mosaic = "mozaik"

    static let storageKey = "ekranTasarimi"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: tr("Standart")
        case .stage: tr("Sahne")
        case .magazine: tr("Dergi")
        case .time: tr("Zaman")
        case .desk: tr("Masa")
        case .mosaic: tr("Mozaik")
        }
    }

    var note: String {
        switch self {
        case .standard: tr("Şimdiki görünüm")
        case .stage: tr("Görüntü bütün ekranı kaplar")
        case .magazine: tr("Açık renkli, büyük başlıklı")
        case .time: tr("Her şey saate göre")
        case .desk: tr("Sütunlu, sık liste")
        case .mosaic: tr("Renkli büyük karolar")
        }
    }

    /// Zemini sabit renkli tasarımlarda yazılar telefonun gece moduna uymaz.
    var scheme: ColorScheme? {
        switch self {
        case .stage, .time: .dark
        case .magazine: .light
        case .standard, .desk, .mosaic: nil
        }
    }
}

/// Canlı, Film ve Dizi'nin ilk sayfası: seçilen ekran tasarımı ya da sade klasör kutuları.
enum Interface: String, CaseIterable, Identifiable {
    case modern = "yeni"
    case classic = "klasik"

    static let storageKey = "arayuz"
    var id: String { rawValue }
    var name: String { self == .modern ? tr("Yeni") : tr("Klasik") }
}
