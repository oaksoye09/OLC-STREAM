import StreamCore
import ObjectiveC
import SwiftUI
import UIKit
import os

/// Uygulamanın zemin ve vurgu renkleri. Tema listesinden ya da "Arka plan rengi" sayfasından seçilir.
struct Palette: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let symbol: String
    /// Boşsa telefonun kendi renkleri kalır.
    let background: UInt32?
    let card: UInt32
    let raised: UInt32
    let accent: UInt32?
    let isLight: Bool

    private init(_ id: String, _ name: String, _ symbol: String, _ background: UInt32?, _ card: UInt32, _ raised: UInt32, _ accent: UInt32?, isLight: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.background = background
        self.card = card
        self.raised = raised
        self.accent = accent
        self.isLight = isLight
    }

    static let storageKey = "tema"

    static let standard = Palette("", tr("Carbon (Varsayılan)"), "moon", nil, 0, 0, nil)

    static let themes = [
        standard,
        Palette("oled", tr("OLED Siyah"), "circle.fill", 0x000000, 0x121214, 0x1F1F22, nil),
        Palette("gece", tr("Gece Mavisi"), "moon.stars", 0x0A1428, 0x14233F, 0x1E3154, 0x5B9DFF),
        Palette("gunbatimi", tr("Gün Batımı"), "sunset", 0x24101A, 0x3A1B26, 0x4D2732, 0xFF8A5B),
        Palette("orman", tr("Orman"), "leaf", 0x0B1C14, 0x142E21, 0x1D3F2E, 0x5FD08A),
        Palette("cam", tr("Cam"), "drop", 0x1B2733, 0x2A3947, 0x384A5A, 0x8FD6F5),
        Palette("acik", tr("Açık"), "sun.max", 0xF4F4F8, 0xFFFFFF, 0xE9E9EF, nil, isLight: true),
    ]

    static let backgrounds = [
        Palette("z-siyah", tr("Siyah"), "circle.lefthalf.filled", 0x000000, 0x141416, 0x222226, 0x3FC8E4),
        Palette("z-gece", tr("Gece Mavisi"), "circle.lefthalf.filled", 0x0B1630, 0x15254A, 0x1F3460, 0x4D94FF),
        Palette("z-murdum", tr("Mürdüm"), "circle.lefthalf.filled", 0x1E0F2B, 0x301B43, 0x40275A, 0xC07BFF),
        Palette("z-grafit", tr("Grafit"), "circle.lefthalf.filled", 0x1C1C1E, 0x2C2C2F, 0x3B3B3F, 0xC9C9D1),
        Palette("z-zumrut", tr("Zümrüt"), "circle.lefthalf.filled", 0x06231A, 0x0E3829, 0x174B38, 0x3DDC97),
        Palette("z-bordo", tr("Bordo"), "circle.lefthalf.filled", 0x2A0B12, 0x43151F, 0x58202C, 0xFF8F4D),
        Palette("z-petrol", tr("Petrol"), "circle.lefthalf.filled", 0x06222A, 0x0F3640, 0x194954, 0x35D0C8),
        Palette("z-kahve", tr("Kahve"), "circle.lefthalf.filled", 0x22170F, 0x36271B, 0x483527, 0xD9A876),
        Palette("z-gul", tr("Gül Kurusu"), "circle.lefthalf.filled", 0x2B151D, 0x43242F, 0x573240, 0xFF8FB4),
        Palette("z-zeytin", tr("Zeytin"), "circle.lefthalf.filled", 0x1B1F0C, 0x2D3316, 0x3D4521, 0xC5DB4A),
        Palette("z-indigo", tr("İndigo"), "circle.lefthalf.filled", 0x15133A, 0x232055, 0x312D6E, 0xA7A0FF),
        Palette("z-celik", tr("Çelik"), "circle.lefthalf.filled", 0x16202A, 0x243240, 0x324454, 0x7FB2DC),
        Palette("z-bronz", tr("Bronz"), "circle.lefthalf.filled", 0x241B08, 0x3A2D12, 0x4D3D1C, 0xE8BC4C),
    ]

    static func find(_ id: String) -> Palette { (themes + backgrounds).first { $0.id == id } ?? standard }

    var scheme: ColorScheme? { background == nil ? nil : isLight ? .light : .dark }
    var backgroundColor: Color { Color(uiColor: UIColor(rgb: background ?? 0x1C1C1E)) }
    var cardColor: Color { Color(uiColor: UIColor(rgb: background == nil ? 0x2C2C2E : card)) }
    var accentColor: Color? { accent.map { Color(uiColor: UIColor(rgb: $0)) } }
}

/// Telefonun zemin renklerini seçilen temanınkilerle değiştirir. Listeler, sayfalar ve kartlar aynı renkleri kullandığı için
/// her ekranın ayrıca boyanması gerekmez.
enum ThemePaint {
    private enum Layer: Sendable { case background, card, raised }

    private static let current = OSAllocatedUnfairLock(initialState: Palette.standard)

    /// İlk ekran çizilmeden çağrılır.
    @MainActor
    static func start() {
        current.withLock { $0 = Palette.find(UserDefaults.standard.string(forKey: Palette.storageKey) ?? "") }
        let colors: [(String, Layer)] = [
            ("systemBackgroundColor", .background), ("secondarySystemBackgroundColor", .card), ("tertiarySystemBackgroundColor", .raised),
            ("systemGroupedBackgroundColor", .background), ("secondarySystemGroupedBackgroundColor", .card),
            ("tertiarySystemGroupedBackgroundColor", .raised),
        ]
        for (name, layer) in colors { replace(name, layer) }
    }

    /// Açık ekranlar da hemen yeni renge geçer.
    @MainActor
    static func use(_ palette: Palette) {
        current.withLock { $0 = palette }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.traitOverrides[ThemeTrait.self] = palette.id }
        }
    }

    private static func replace(_ name: String, _ layer: Layer) {
        guard let method = class_getClassMethod(UIColor.self, NSSelectorFromString(name)),
            let original = UIColor.perform(NSSelectorFromString(name))?.takeUnretainedValue() as? UIColor
        else { return }
        let color = UIColor { traits in
            // Değer okunmazsa tema değişince renk yeniden hesaplanmaz.
            _ = traits[ThemeTrait.self]
            let palette = current.withLock { $0 }
            guard let background = palette.background else { return original.resolvedColor(with: traits) }
            switch layer {
            case .background: return UIColor(rgb: background)
            case .card: return UIColor(rgb: palette.card)
            case .raised: return UIColor(rgb: palette.raised)
            }
        }
        let getter: @convention(block) (AnyObject) -> UIColor = { _ in color }
        method_setImplementation(method, imp_implementationWithBlock(getter))
    }
}

private struct ThemeTrait: UITraitDefinition {
    static let defaultValue = ""
    static let affectsColorAppearance = true
}
