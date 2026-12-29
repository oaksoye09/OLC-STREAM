import SwiftUI

/// Ekran şu an yatay mı. iPhone'un boy sınıfına bakılmaz: iOS 27'de telefon yan çevrilince her zaman değişmiyor,
/// ayrı denetleyicide duran sekmelere de geç ulaşabiliyor. Ekranın kendi ölçüsü yanılmaz.
@MainActor
@Observable
final class ScreenShape {
    static let shared = ScreenShape()
    var isLandscape = false
}

extension View {
    /// Bütün ekranı kaplayan sayfaya konur. Üstünde pencere açıkken alttaki sayfa ölçülmediği için oynatıcılarda da vardır.
    func measuresScreen() -> some View {
        background {
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide in
                    if ScreenShape.shared.isLandscape != isWide { ScreenShape.shared.isLandscape = isWide }
                }
        }
    }
}
