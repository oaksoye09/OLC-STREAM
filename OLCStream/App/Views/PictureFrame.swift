import StreamCore
import SwiftUI

extension PictureRatio {
    static let storageKey = "goruntuOrani"
}

/// Görüntüyü seçilen orana getirir. Taşan kısım ekranın dışında kalır.
struct PictureFrame<Content: View>: View {
    /// Yayının boyutu. Görüntü gelene kadar sıfırdır.
    let videoSize: @MainActor () -> CGSize
    @ViewBuilder let content: Content
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.fit
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { screen in
            let scale = ratio.scale(video: size, screen: screen.size)
            content
                .frame(width: screen.size.width, height: screen.size.height)
                .scaleEffect(x: scale.width, y: scale.height)
        }
        .clipped()
        .task {
            // Oynatıcılar boyutu haber vermez. Bölüm veya kanal değişince boyut da değişebilir.
            while !Task.isCancelled {
                let current = videoSize()
                if current.width > 0, current != size { size = current }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

struct PictureRatioPicker: View {
    /// iPhone'un kendi oynatıcısı yalnızca ilk üçünü yapabilir.
    var isSystemPlayer = false
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.fit

    var body: some View {
        Picker(selection: $ratio) {
            ForEach(PictureRatio.allCases.filter { !isSystemPlayer || [.fit, .fill, .stretch].contains($0) }) {
                Text($0.name).tag($0)
            }
        } label: {
            Label("Görüntü oranı", systemImage: "aspectratio")
        }
    }
}
