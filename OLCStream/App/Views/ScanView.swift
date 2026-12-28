import AVFoundation
import StreamCore
import SwiftUI

/// "Tara" ekranına giden bağlantının değeri.
struct Scan: Hashable {
    let kind: MediaKind
}

/// Araba radyosundaki tarama gibi: karışık kanalları, filmleri veya dizileri sesli olarak on ikişer saniye gösterir.
struct ScanView: View {
    @Environment(AppModel.self) private var model
    let kind: MediaKind
    @State private var items: [MediaItem] = []
    @State private var index = 0
    /// Gösterilenin görüntüsü geldi mi. Süre o andan sonra işler.
    @State private var isPlaying = false
    @State private var progress = 0.0
    /// Kanal açılırken bağlantı bırakılır, çoğu hesap tek bağlantıya izin verir.
    @State private var isPaused = false

    private static let seconds = 12.0

    private struct Turn: Equatable {
        let index: Int
        let isPlaying: Bool
        let isPaused: Bool
    }

    var body: some View {
        VStack(spacing: 24) {
            if items.indices.contains(index) {
                let item = items[index]
                picture(of: item)
                VStack(spacing: 6) {
                    Text(item.name).font(.title2.bold()).multilineTextAlignment(.center).lineLimit(3)
                    SourceLabel(item: item)
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    NavigationLink(value: item) {
                        Label("Burada kal", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .mainButton()
                    Button(action: advance) {
                        Label("Geç", systemImage: "forward.end").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                }
                .controlSize(.large)
                .padding()
            } else {
                ContentUnavailableView("Taranacak içerik yok", systemImage: "tray")
            }
        }
        .navigationTitle("Tara")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .stopsRadio()
        .onAppear {
            // Alttaki sayfanın ön izlemesi bağlantısını bıraksın.
            NotificationCenter.default.post(name: .channelWillOpen, object: nil)
            isPaused = false
            UIApplication.shared.isIdleTimerDisabled = true
            // Sessiz moddayken de ses gelsin.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if items.isEmpty { items = pick() }
        }
        .onDisappear {
            isPaused = true
            isPlaying = false
            progress = 0
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { _ in isPaused = true }
        .task(id: Turn(index: index, isPlaying: isPlaying, isPaused: isPaused)) {
            guard isPlaying, !isPaused else { return }
            withAnimation(.linear(duration: Self.seconds)) { progress = 1 }
            if (try? await Task.sleep(for: .seconds(Self.seconds))) != nil { advance() }
        }
    }

    private func picture(of item: MediaItem) -> some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { Artwork(item: item).frame(width: 110, height: 110).clipShape(.rect(cornerRadius: 18)) }
            .overlay {
                if !isPaused {
                    Group {
                        if kind == .live {
                            SilentChannel(item: item, hasSound: true, onReady: ready, onFailure: advance)
                        } else {
                            TitlePreview(item: item, hasSound: true, onReady: ready, onFailure: advance)
                        }
                    }
                    .id("\(index)")
                }
            }
            .overlay { if !isPlaying { ProgressView().tint(.white).frame(maxHeight: .infinity, alignment: .bottom).padding() } }
            .overlay(alignment: .bottom) { ProgressView(value: progress).opacity(isPlaying ? 1 : 0) }
            .clipped()
    }

    private func ready() { isPlaying = true }

    private func advance() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            isPlaying = false
            progress = 0
            if index + 1 < items.count {
                index += 1
            } else {
                items = pick()
                index = 0
            }
        }
    }

    /// Gizli ve kilitli kategoriler `catalog` içinde zaten yoktur.
    private func pick() -> [MediaItem] {
        guard let catalog = model.catalog(of: kind) else { return [] }
        if kind == .live { return catalog.channelMix(round: .random(in: 0..<1_000_000), count: 60) }
        return Array(catalog.sections.flatMap(\.items).shuffled().prefix(60))
    }
}
