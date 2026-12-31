import Foundation
import Testing
@testable import StreamCore

@Test func everyWeatherHasItsOwnSkyTones() {
    for code in 0...99 {
        for isDay in [true, false] {
            for (temperature, wind) in [(20.0, 5.0), (-10, 5), (0, 45), (20, 70)] {
                let name = Weather(temperature: temperature, code: code, isDay: isDay, wind: wind).pictureName()
                #expect(SkyTones.all[name] != nil, "\(name)")
            }
        }
    }
    #expect(SkyTones.all["hava-dogum"] != nil && SkyTones.all["hava-batim"] != nil)
}

/// Arka planın en açık yerinde bile beyaz yazı okunur (WCAG büyük yazı sınırı 3).
@Test func whiteTextIsReadableOnSkyTones() {
    func light(_ color: UInt32) -> Double {
        func part(_ shift: UInt32) -> Double {
            let value = Double((color >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
    }
    for (name, tones) in SkyTones.all {
        for color in [tones.top, tones.middle, tones.bottom].compactMap({ $0 }) { #expect(1.05 / (light(color) + 0.05) >= 3.8, "\(name)") }
    }
}
