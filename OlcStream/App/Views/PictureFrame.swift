import StreamCore
import SwiftUI

extension PictureRatio {
    static let storageKey = "goruntuOrani"
}

/// Görüntüyü seçilen orana getirir. Taşan kısım ekranın dışında kalır.
struct PictureFrame<Content: View>: View {
    /// Yayının boyutu. Görüntü gelene kadar sıfırdır.
    var fills = false
    let videoSize: @MainActor () -> CGSize
    @ViewBuilder let content: Content
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { screen in
            // Bütün ekrana yayılan tasarımda başka oran seçilmediyse boşluk kalmaz.
            let scale = fills && ratio == .automatic
                ? PictureRatio.filling(video: size, screen: screen.size) : ratio.scale(video: size, screen: screen.size)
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

/// Görüntünün üstündeki tuşların ve bilginin ne kadar sonra gizleneceği.
struct ControlTimePicker: View {
    @AppStorage(LiveSettings.controlSeconds) private var seconds = LiveSettings.defaultControlSeconds

    var body: some View {
        Picker(selection: $seconds) {
            ForEach([2, 3, 4, 5, 8, 10, 15, 30], id: \.self) { Text("\($0) saniye").tag($0) }
        } label: {
            Label("Bilgi çubuğu süresi", systemImage: "timer")
        }
    }
}

/// Oranlar arka arkaya denenebilsin diye seçince kapanmayan sayfa. Hazır seçim listesi her seçimde geri döner.
struct PictureRatioLink: View {
    /// iPhone'un kendi oynatıcısı yalnızca ilk üçünü yapabilir.
    let isSystemPlayer: Bool
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic

    var body: some View {
        NavigationLink {
            PictureRatioPage(isSystemPlayer: isSystemPlayer)
        } label: {
            LabeledContent {
                Text(ratio.name)
            } label: {
                Label("Görüntü oranı", systemImage: "aspectratio")
            }
        }
    }
}

private struct PictureRatioPage: View {
    let isSystemPlayer: Bool
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic

    private var choices: [PictureRatio] {
        isSystemPlayer ? PictureRatio.common : PictureRatio.allCases
    }

    var body: some View {
        List {
            ForEach(choices) { choice in
                Button { ratio = choice } label: {
                    HStack {
                        Text(choice.name)
                        Spacer()
                        if choice == ratio { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == ratio ? .isSelected : [])
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("Görüntüye çift dokununca ya da iki parmağını açıp kapatınca da değişir.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
        }
        .navigationTitle("Görüntü oranı")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PictureRatioPicker: View {
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic

    var body: some View {
        Picker(selection: $ratio) {
            ForEach(PictureRatio.allCases) {
                Text($0.name).tag($0)
            }
        } label: {
            Label("Görüntü oranı", systemImage: "aspectratio")
        }
    }
}

extension View {
    /// Yatayda üst tuşlar görüntünün üstünde durur, yer kaplamaz. `showsBar` yanlışken gizlenir.
    func playerBar(showsBar: Bool) -> some View { modifier(PlayerBar(showsBar: showsBar)) }
}

private struct PlayerBar: ViewModifier {
    @State private var screen = ScreenShape.shared
    let showsBar: Bool

    func body(content: Content) -> some View {
        let isLandscape = screen.isLandscape
        content
            .toolbar(isLandscape && !showsBar ? .hidden : .automatic, for: .navigationBar)
            .toolbarBackground(isLandscape ? Visibility.hidden : .automatic, for: .navigationBar)
            .toolbarColorScheme(isLandscape ? .dark : nil, for: .navigationBar)
            .statusBarHidden(isLandscape)
            .persistentSystemOverlays(isLandscape ? .hidden : .automatic)
    }
}
