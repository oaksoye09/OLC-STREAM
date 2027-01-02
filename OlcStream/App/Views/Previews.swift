import AVFoundation
import StreamCore
import SwiftUI

extension Notification.Name {
    /// Bir kanal açılmak üzere. Tek bağlantılı hesaplar için ön izlemeler yayını bırakır.
    static let channelWillOpen = Notification.Name("channelWillOpen")
    /// Ön izlenen kanal açılamadı. Nesnesi kanalın kimliğidir.
    static let channelPreviewFailed = Notification.Name("channelPreviewFailed")
    /// Karttaki görüntü ya da ses geldi, seçilen süre o andan sonra işler. Nesnesi kartın kimliğidir.
    static let previewStarted = Notification.Name("previewStarted")
}

extension View {
    /// Basılı tutunca kanalın sessiz canlı görüntüsü. Bırakınca hesabın bağlantısı da bırakılır.
    func channelPreview(_ item: MediaItem) -> some View {
        modifier(ChannelMenu(item: item))
    }

    /// Basılı tutunca YouTube yayınının sessiz ön izlemesi.
    func videoPreview(_ video: WebVideo) -> some View {
        contextMenu {
            ShareLink(tr("Paylaş"), item: video.page)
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
            RenameButton(channel: item)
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

/// Yayın açılana kadar veya açılamazsa kanalın logosu görünür.
struct ChannelPreview: View {
    let item: MediaItem

    var body: some View {
        ZStack {
            Color.black
            Artwork(item: item).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 14))
            SilentChannel(item: item, skipsOffAir: false)
        }
        .overlay(alignment: .bottomLeading) {
            Text(item.shownName)
                .font(.headline)
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 3)
                .padding(12)
        }
        .frame(width: PreviewSize.width, height: PreviewSize.height)
    }
}

/// Kanalın ön izlemesi, istenmedikçe sessizdir. Görüntü gelene kadar saydamdır, ekrandan kalkınca bağlantı bırakılır.
/// iPhone'un oynatıcısı yayını açamazsa VLC denenir, o da açamazsa `channelPreviewFailed` gönderilir.
struct SilentChannel: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// Kaydırırken geçilen her kanala bağlanmamak için beklenen süre.
    var delay: Duration = .zero
    var hasSound = false
    /// Kendiliğinden başlayan ön izleme, başka uygulamada çalan müziği durdurmaz.
    var yieldsToMusic = true
    /// "Yayın yok" ekranı veren kanal açılmamış sayılır.
    var skipsOffAir = true
    var onReady: () -> Void = {}
    var onFailure: () -> Void = {}
    @State private var player = AVPlayer()
    @State private var embedded: VLCPlayback?
    @State private var embeddedURL: URL?
    @State private var sound: Bool?
    @State private var reopening: Task<Void, Never>?
    /// iPhone'un oynatıcısının açamadığı sunucular. Sonraki kanalları beklemeden VLC ile başlar.
    @MainActor private static var embeddedHosts: Set<String> = []

    var body: some View {
        ZStack {
            PreviewLayer(player: player)
            // VLC ilk kareden önce siyah bir zemin çizer.
            if let embedded { EmbeddedSurface(playback: embedded).opacity(embedded.time > 0 ? 1 : 0) }
        }
        .task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            // Sessiz de olsa oynatmak başka uygulamadaki müziği durdurur.
            while yieldsToMusic, await PreviewSound.isOtherPlaying() {
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            }
            if skipsOffAir, OffAirScreen.isKnown(item.id) { return fail() }
            if isAudible { await PreviewSound.activateQuietly() }
            if Task.isCancelled { return }
            for attempt in 0..<2 {
                // Sunucunun eski bağlantıyı bırakması beklenir, çoğu hesap tek bağlantıya izin verir.
                if attempt > 0 { guard (try? await Task.sleep(for: .seconds(1))) != nil else { return } }
                if await open() {
                    FloatingTour.shared.offer(embedded == nil ? player : nil, id: item.id)
                    NotificationCenter.default.post(name: .previewStarted, object: item.id)
                    onReady()
                    if isAudible { await reopenWithSound() }
                    if skipsOffAir { await watchOffAir() }
                    return
                }
                close()
                if Task.isCancelled { return }
            }
            fail()
        }
        .onChange(of: hasSound) { _, isOn in soundChanged(to: isOn) }
        .onDisappear {
            reopening?.cancel()
            close()
        }
    }

    private func fail() {
        NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id)
        onFailure()
    }

    /// İlk kare boş gelebilir, bu yüzden birkaç saniye sonra bir daha bakılır.
    private func watchOffAir() async {
        for wait in [Duration.milliseconds(300), .seconds(3)] {
            guard (try? await Task.sleep(for: wait)) != nil, !FloatingTour.shared.isUsing(player) else { return }
            let isOffAir: Bool
            if let embedded {
                isOffAir = await OffAirScreen.isShown(in: embedded)
            } else if let stream = player.currentItem {
                isOffAir = await OffAirScreen.isShown(in: stream)
            } else {
                return
            }
            guard !Task.isCancelled else { return }
            if isOffAir {
                OffAirScreen.mark(item.id)
                // Pencereye geçtiyse sırayı pencere ilerletir.
                if FloatingTour.shared.isUsing(player) { return }
                close()
                return fail()
            }
        }
    }

    private func close() {
        // Kart küçük pencereye geçtiyse orada oynamayı sürdürür.
        if FloatingTour.shared.isUsing(player) { return }
        player.replaceCurrentItem(with: nil)
        embedded?.stop()
        embedded = nil
    }

    /// Görüntü gelince `true` döner.
    private func open() async -> Bool {
        var address = model.liveURL(for: item)
        if item.addonID != nil { address = try? await model.resolvedLiveURL(for: item) }
        guard let url = address, !Task.isCancelled else { return false }
        let host = url.host ?? ""
        let triesSystem = !LivePlayback.startsEmbedded(url) && !Self.embeddedHosts.contains(host)
        if triesSystem {
            let stream = StreamIdentity.item(url: url)
            stream.preferredForwardBufferDuration = 1
            // Küçük görüntü için en düşük kalite yeter, mobil internet harcanmaz.
            stream.preferredPeakBitRate = isAudible ? 4_000_000 : 1_500_000
            player.isMuted = !isAudible
            player.replaceCurrentItem(with: stream)
            // Tampon dolmadan ilk kareyle başlar.
            player.playImmediately(atRate: 1)
            // Bazı yayınlarda hata vermeden bekler veya yalnızca sesi çalar, görüntünün boyutu gelmez.
            if await waits(3, for: { stream.presentationSize != .zero }, orUntil: { stream.status == .failed }) { return true }
            player.replaceCurrentItem(with: nil)
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return false }
        }
        let playback = VLCPlayback(url: model.rawLiveURL(for: item) ?? url, opensFast: true, buffer: 0, isSilent: !isAudible, caching: 300)
        embedded = playback
        embeddedURL = model.rawLiveURL(for: item) ?? url
        playback.play()
        guard await waits(8, for: { playback.time > 0 }, orUntil: { playback.phase == .failed || playback.phase == .ended })
        else { return false }
        if triesSystem { Self.embeddedHosts.insert(host) }
        return true
    }

    /// Yayın açılırken düğmeye basıldıysa son istenen geçerlidir.
    private var isAudible: Bool { sound ?? hasSound }

    /// Yayın sürerken yalnızca sesi değişir. Yeniden bağlanmak, tek bağlantılı hesapta görüntüyü düşürüyordu.
    private func soundChanged(to isOn: Bool) {
        sound = isOn
        player.isMuted = !isOn
        player.currentItem?.preferredPeakBitRate = isOn ? 4_000_000 : 1_500_000
        embedded?.isMuted = !isOn
        // Yeniden açılma sürüyorsa yarıda kesilmez, son istenen ses ona da uygulanır.
        guard isOn, reopening == nil else { return }
        reopening = Task {
            await PreviewSound.activateQuietly()
            await reopenWithSound()
            reopening = nil
        }
    }

    /// VLC sessiz açıldıysa sesi sonradan gelmez: eski bağlantı bırakılır, aynı yayın sesiyle açılır.
    private func reopenWithSound() async {
        guard !Task.isCancelled, let old = embedded, old.isSilent, old.time > 0, let url = embeddedURL else { return }
        old.stop()
        embedded = nil
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        let playback = VLCPlayback(url: url, opensFast: true, buffer: 0, isSilent: false, caching: 400)
        playback.isMuted = !isAudible
        embedded = playback
        playback.play()
        let hasFailed = { playback.phase == .failed || playback.phase == .ended }
        let isOpen = await waits(10, for: { playback.time > 0 }, orUntil: hasFailed)
        guard !Task.isCancelled else { return }
        if isOpen {
            NotificationCenter.default.post(name: .previewStarted, object: item.id)
        } else {
            NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id)
        }
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

struct PreviewLayer: UIViewRepresentable {
    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    /// Oynatıcının ekrandaki görüntüsü. Küçük pencere ondan doğar.
    @MainActor private static let views = NSMapTable<AVPlayer, LayerView>.weakToWeakObjects()

    @MainActor static func view(of player: AVPlayer) -> LayerView? { views.object(forKey: player) }

    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        Self.views.setObject(view, forKey: player)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    static func dismantleUIView(_ view: LayerView, coordinator: ()) {
        if let player = view.playerLayer.player, FloatingTour.shared.isUsing(player) { return FloatingTour.shared.keep(view) }
        view.playerLayer.player?.replaceCurrentItem(with: nil)
    }
}
