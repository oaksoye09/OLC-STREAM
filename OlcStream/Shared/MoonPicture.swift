import StreamCore
import SwiftUI

/// Ayın o anki görüntüsü. Resimler NASA'nın ay haritasından ve yükseklik ölçümünden, altı derece arayla hazırlandı.
struct MoonPicture: View {
    let date: Date
    /// Bilinirse ay, oradan göründüğü gibi eğik durur.
    var spot: MoonSky.Spot?
    /// Verilirse resim önce bu boya küçültülür. Widget'ın belleği azdır, takvimde onlarca ay durur.
    var side: CGFloat?

    private static let count = 60

    var body: some View {
        let sky = MoonSky(at: date, spot: spot)
        let index = Int((sky.elongation / 360 * Double(Self.count)).rounded()) % Self.count
        Group {
            if let picture = picture(index) {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Image(systemName: MoonPhase(at: date).symbol).resizable().scaledToFit()
            }
        }
        .clipShape(.circle)
        .rotationEffect(.degrees(sky.tilt))
        .accessibilityHidden(true)
    }

    private func picture(_ index: Int) -> UIImage? {
        let picture = UIImage(named: "ay-\(index < 10 ? "0" : "")\(index).jpg")
        guard let side else { return picture }
        return picture?.preparingThumbnail(of: CGSize(width: side * 3, height: side * 3)) ?? picture
    }
}
