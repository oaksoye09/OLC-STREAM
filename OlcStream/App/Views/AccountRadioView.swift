import StreamCore
import SwiftUI

/// Hesaptaki bir radyo kategorisi.
struct AccountRadio: Hashable {
    let id: String
}

struct AccountRadioView: View {
    @Environment(AppModel.self) private var model
    let category: AccountRadio

    var body: some View {
        let section = model.catalog(of: .live)?.section(id: category.id)
        let title = section?.category.name ?? tr("Radyo")
        AccountRadioList(items: section?.items ?? [], title: title)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Dokunulan radyo sayfadan çıkmadan çalar, çalan radyo listenin üstünde durur.
struct AccountRadioList: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(\.channelHere) private var channelHere
    @Environment(\.closesChannelHere) private var closesChannelHere
    let items: [MediaItem]
    let title: String
    /// Son dokunulan radyo ve aynı radyonun henüz denenmemiş hesapları.
    @State private var opened: MediaItem?
    @State private var left: [MediaItem] = []
    /// Açılmakta olan yayın ve başladığı an.
    @State private var tried: (item: MediaItem, at: ContinuousClock.Instant)?
    /// Hiçbir hesap radyonun adresini vermedi.
    @State private var hasNoAddress = false
    @State private var opening: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            RadioBar().padding(.top, 8)
            if let opened, hasNoAddress || (radio.phase == .failed && left.isEmpty && isCurrent(opened)) {
                NavigationLink(tr("TV oynatıcısında dene"), value: opened).glassButton().padding(.bottom, 8)
            }
            List(items) { item in
                Button { play(item, in: items, title: title) } label: { row(item) }
                    .buttonStyle(CardRowStyle())
                    .swipeActions { FavoriteButton(item: item).tint(.gray) }
                    .contextMenu { FavoriteButton(item: item) }
                    .channelCard(isSelected: isCurrent(item))
            }
            .cardList()
        }
        .sensoryFeedback(.selection, trigger: opened?.id)
        // Radyo bu hesapta açılmadıysa öteki hesaptaki denenir.
        .onChange(of: radio.phase) { _, phase in
            guard let opened, isCurrent(opened) else { return }
            if let tried, phase == .playing || phase == .failed {
                // Çabuk açılan hesap sonraki sefere önce denenir.
                self.tried = nil
                let duration = tried.at.duration(to: .now) / .seconds(1)
                model.updateStreamHistory {
                    if phase == .playing { $0.opened(tried.item, after: duration) } else { $0.failed(tried.item) }
                }
            }
            if phase == .failed, !left.isEmpty { openNext(opened, in: items, title: title) }
        }
        .onDisappear { opening?.cancel() }
    }

    private func isCurrent(_ item: MediaItem) -> Bool {
        guard let station = radio.station else { return false }
        return station.isFromAccount && station.id == RadioStation(item, url: station.url, category: "").id
    }

    private func play(_ item: MediaItem, in items: [MediaItem], title: String) {
        // Çalan radyoya yeniden dokunmak yayını baştan başlatmaz.
        if isCurrent(item), radio.isOn { return radio.stay() }
        opened = item
        hasNoAddress = false
        // Üstte açık televizyon kanalı kapanır, ikisi birden ses vermez.
        let hadChannel = channelHere != nil
        closesChannelHere?()
        left = model.streamHistory.ranked(model.variants(of: item))
        if left.isEmpty { left = [item] }
        model.markWatched(item)
        openNext(item, in: items, title: title, waits: hadChannel)
    }

    private func openNext(_ item: MediaItem, in items: [MediaItem], title: String, waits: Bool = false) {
        let variant = left.removeFirst()
        opening?.cancel()
        opening = Task {
            // Kapanan kanal hesabın bağlantısını ve kilit ekranını bırakmış olur.
            if waits { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            var url = variant.addonID == nil ? model.liveURL(for: variant) : nil
            if url == nil { url = try? await model.resolvedLiveURL(for: variant) }
            guard !Task.isCancelled else { return }
            guard let url else {
                if left.isEmpty { hasNoAddress = true } else { openNext(item, in: items, title: title) }
                return
            }
            let station = RadioStation(item, url: url, category: title)
            // Kilit ekranındaki ileri ve geri düğmeleri bu listede gezer.
            let list = items.compactMap { other -> RadioStation? in
                if other.id == item.id { return station }
                guard other.addonID == nil, let url = model.liveURL(for: other) else { return nil }
                return RadioStation(other, url: url, category: title)
            }
            tried = (variant, .now)
            radio.play(station, in: list)
        }
    }

    private func row(_ item: MediaItem) -> some View {
        let isPlaying = isCurrent(item)
        return HStack(spacing: 12) {
            Artwork(item: item).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.shownName).fontWeight(isPlaying ? .semibold : .regular).lineLimit(2)
                SourceLabel(item: item)
            }
            Spacer(minLength: 0)
            if model.isFavorite(item) {
                Image(systemName: "star.fill").foregroundStyle(.secondary).accessibilityLabel(tr("Favori"))
            }
            if isPlaying { Image(systemName: "waveform").foregroundStyle(.tint).accessibilityLabel(tr("Çalıyor")) }
        }
        .contentShape(.rect)
    }
}
