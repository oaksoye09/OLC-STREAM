import SwiftUI

/// Ekran şu an yatay mı. iPhone'un boy sınıfına bakılmaz: iOS 27'de telefon yan çevrilince her zaman değişmiyor,
/// ayrı denetleyicide duran sekmelere de geç ulaşabiliyor. Ekranın kendi ölçüsü yanılmaz.
@MainActor
@Observable
final class ScreenShape {
    static let shared = ScreenShape()
    var isLandscape = false
    /// Canlı kanal telefon dikken de bütün ekranı kaplıyor.
    var fillsPortrait = false
    /// Kanal bütün ekranı kaplıyor, yatay ya da dik.
    var isFull: Bool { isLandscape || fillsPortrait }
}

/// Kanal bütün ekranı kaplayınca kalkan parça. Tam ekrana yalnızca bu bakar, sayfanın kalanı yeniden kurulmaz.
struct UnlessFull<Content: View>: View {
    let hides: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if !(hides && ScreenShape.shared.isFull) { content }
    }
}

extension View {
    /// Bütün ekranı kaplayan sayfaya konur. Üstünde pencere açıkken alttaki sayfa ölçülmediği için oynatıcılarda da vardır.
    /// Sayfanın yalnızca bir bölümünü kaplayan oynatıcı ölçmez: dikeyde de eni boyundan büyüktür.
    func measuresScreen(_ coversScreen: Bool = true) -> some View {
        background {
            if coversScreen {
                Color.clear
                    .ignoresSafeArea()
                    .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide in
                        if ScreenShape.shared.isLandscape != isWide { ScreenShape.shared.isLandscape = isWide }
                    }
            }
        }
    }
}
