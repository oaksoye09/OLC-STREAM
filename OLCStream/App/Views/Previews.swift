import AVFoundation
import StreamCore
import SwiftUI

extension View {
    /// Basılı tutunca kanalın sessiz canlı görüntüsü. Bırakınca hesabın bağlantısı da bırakılır.
    func channelPreview(_ item: MediaItem) -> some View {
        modifier(ChannelMenu(item: item))
    }

    /// Basılı tutunca YouTube yayınının sessiz ön izlemesi.
    func videoPreview(_ video: WebVideo) -> some View {
        contextMenu {
            ShareLink("Paylaş", item: video.page)
        } preview: {
            YouTubePlayer(video: video, isMuted: true, showsControls: false, onFailure: {}, openPage: { _ in })
                .frame(width: PreviewSize.width, height: PreviewSize.height)
        }
    }
}

private struct ChannelMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    func body(content: Content) -> some View {
        content.contextMenu {
            FavoriteButton(item: item)
        } preview: {
            // iPhone ön izlemeyi ayrı bir pencerede kurar, ekranın ortamı oraya geçmez. Model verilmezse uygulama kapanır.
            ChannelPreview(item: item).environment(model)
        }
    }
}

/// YouTube oynatıcısı en az 200 nokta yükseklik ister.
private enum PreviewSize {
    static let width: CGFloat = 356
    static let height: CGFloat = 200
}

/// Yalnızca iPhone'un kendi oynatıcısını kullanır. Onun açamadığı yayınlarda kanalın logosu kalır.
struct ChannelPreview: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var player = AVPlayer()

    var body: some View {
        ZStack {
            Color.black
            Artwork(item: item).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 14))
            PreviewLayer(player: player)
        }
        .overlay(alignment: .bottomLeading) {
            Text(item.name)
                .font(.headline)
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 3)
                .padding(12)
        }
        .frame(width: PreviewSize.width, height: PreviewSize.height)
        .task {
            var url = model.liveURL(for: item)
            if item.addonID != nil { url = try? await model.resolvedLiveURL(for: item) }
            guard let url, !Task.isCancelled else { return }
            player.isMuted = true
            let stream = AVPlayerItem(url: url)
            stream.preferredForwardBufferDuration = 1
            // Küçük görüntü için en düşük kalite yeter, mobil internet harcanmaz.
            stream.preferredPeakBitRate = 1_500_000
            player.replaceCurrentItem(with: stream)
            player.play()
        }
        .onDisappear { player.replaceCurrentItem(with: nil) }
    }
}

private struct PreviewLayer: UIViewRepresentable {
    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    static func dismantleUIView(_ view: LayerView, coordinator: ()) {
        view.playerLayer.player?.replaceCurrentItem(with: nil)
    }
}
