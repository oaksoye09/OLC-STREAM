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
        case .standard: "Standart"
        case .stage: "Sahne"
        case .magazine: "Dergi"
        case .time: "Zaman"
        case .desk: "Masa"
        case .mosaic: "Mozaik"
        }
    }

    var note: String {
        switch self {
        case .standard: "Şimdiki görünüm"
        case .stage: "Görüntü bütün ekranı kaplar"
        case .magazine: "Açık renkli, büyük başlıklı"
        case .time: "Her şey saate göre"
        case .desk: "Sütunlu, sık liste"
        case .mosaic: "Renkli büyük karolar"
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
    var name: String { self == .modern ? "Yeni" : "Klasik" }
}
