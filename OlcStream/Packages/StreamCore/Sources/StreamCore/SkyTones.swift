/// Hava sayfasının arka plan renkleri, gökyüzü resimlerinden alınıp beyaz yazı okunacak kadar koyultuldu.
public struct SkyTones: Equatable, Sendable {
    /// 0xRRGGBB
    public let top: UInt32
    public let bottom: UInt32
    /// Yalnızca gün doğumu ve batımında: sayfanın ortası ve kartlar, iPhone'un Hava Durumu'ndaki gibi.
    public let middle: UInt32?
    public let card: UInt32?

    init(_ top: UInt32, _ bottom: UInt32, middle: UInt32? = nil, card: UInt32? = nil) {
        self.top = top
        self.bottom = bottom
        self.middle = middle
        self.card = card
    }

    /// `Weather.pictureName` ile bulunur.
    public init(picture: String) {
        self = Self.all[picture] ?? Self(0x171C47, 0x2E3566)
    }

    static let all: [String: SkyTones] = [
        "hava-acik-gunduz": Self(0x2468AE, 0x3F86C2), "hava-acik-gece": Self(0x171C47, 0x2E3566),
        "hava-parcali-gunduz": Self(0x2C659F, 0x447DAF), "hava-parcali-gece": Self(0x1A1B4B, 0x2F3768),
        "hava-bulutlu-gunduz": Self(0x45617B, 0x5A7791), "hava-bulutlu-gece": Self(0x151D37, 0x2F3B57),
        "hava-kapali-gunduz": Self(0x425467, 0x5A6B7D), "hava-kapali-gece": Self(0x19232D, 0x36424F),
        "hava-ruzgar-gunduz": Self(0x2C647F, 0x427D97), "hava-ruzgar-gece": Self(0x0F1F53, 0x293B70),
        "hava-yagmur-gunduz": Self(0x1B4D6A, 0x3A6685), "hava-yagmur-gece": Self(0x0B2536, 0x24435A),
        "hava-saganak-gunduz": Self(0x0E3D61, 0x2F5C80), "hava-saganak-gece": Self(0x061C30, 0x1D3D58),
        "hava-simsek-gunduz": Self(0x361E5A, 0x54397F), "hava-simsek-gece": Self(0x241440, 0x3B2A5E),
        "hava-dolu-gunduz": Self(0x0F4F58, 0x2F6D76), "hava-dolu-gece": Self(0x06262C, 0x1E464E),
        "hava-kar-gunduz": Self(0x4C647A, 0x607A93), "hava-kar-gece": Self(0x233243, 0x3F5268),
        "hava-sulukar-gunduz": Self(0x415E78, 0x55738C), "hava-sulukar-gece": Self(0x1E2F42, 0x38506A),
        "hava-tipi-gunduz": Self(0x566473, 0x69798A), "hava-tipi-gece": Self(0x38414B, 0x4F5A66),
        "hava-firtina-gunduz": Self(0x1E4D65, 0x3D6780), "hava-firtina-gece": Self(0x0E2331, 0x2A4152),
        "hava-buz-gunduz": Self(0x26607C, 0x3C7893), "hava-buz-gece": Self(0x153158, 0x2B4B78),
        "hava-sis-gunduz": Self(0x574F64, 0x6F6A84), "hava-sis-gece": Self(0x1D1A22, 0x3A3848),
        "hava-toz-gunduz": Self(0x6E5227, 0x86693C), "hava-toz-gece": Self(0x3D2811, 0x5A4020),
        "hava-dogum": Self(0x202F4E, 0x84687F, middle: 0x464A6D, card: 0x3E3478),
        "hava-batim": Self(0x232B4F, 0x8C6273, middle: 0x55486C, card: 0x3E3478),
    ]
}
