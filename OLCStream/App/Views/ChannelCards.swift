import StreamCore
import SwiftUI

/// Canlı'daki çerçeveli kutu: opak zemin, ince kenar. Seçili olan uygulamanın rengiyle çevrilir.
struct FramedCard: View {
    static let inset: CGFloat = 12
    var radius: CGFloat = 20
    var isSelected = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        shape
            .fill(Color(.secondarySystemBackground))
            .overlay { if isSelected { shape.fill(.tint).opacity(0.14) } }
            .overlay {
                shape.strokeBorder(
                    isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.14)), lineWidth: isSelected ? 1.5 : 1)
            }
    }
}

/// Her biri kendi çerçevesinde duran kanal satırları.
struct ChannelCards: View {
    let channels: [MediaItem]
    /// Kanal kimliğine göre adın altında yazan açıklama.
    var details: [String: String] = [:]
    /// Doluysa satırlar sürüklenir.
    var move: ((IndexSet, Int) -> Void)?

    var body: some View {
        ForEach(channels) { FramedChannel(channel: $0, detail: details[$0.id]) }
            .onMove(perform: move)
    }
}

/// Açık kanalı satır kendisi okur, kanal değişince bütün liste yeniden kurulmaz.
private struct FramedChannel: View {
    @Environment(\.channelHere) private var channelHere
    let channel: MediaItem
    let detail: String?

    var body: some View {
        MediaRow(item: channel, detail: detail).channelCard(isSelected: channel.id == channelHere)
    }
}

extension View {
    func channelCard(isSelected: Bool) -> some View {
        frame(minHeight: 52)
            .listRowInsets(EdgeInsets(top: 12, leading: FramedCard.inset + 14, bottom: 12, trailing: FramedCard.inset + 14))
            .listRowSeparator(.hidden)
            .listRowBackground(
                FramedCard(isSelected: isSelected).padding(.horizontal, FramedCard.inset).padding(.vertical, 4))
    }

    /// Kanal kartlarının listesi. Satırlar kendi çerçevesini çizdiği için liste zemin çizmez.
    func cardList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4, for: .scrollContent)
    }

    /// Dikeyde görüntüyü çerçeveye alır. Yatayda görüntü ekranı kapladığı için çerçeve kalkar.
    func framedVideo(_ isFramed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: isFramed ? 20 : 0)
        return clipShape(shape)
            .overlay { shape.strokeBorder(.primary.opacity(isFramed ? 0.14 : 0), lineWidth: 1).allowsHitTesting(false) }
            .padding(.horizontal, isFramed ? FramedCard.inset : 0)
            .padding(.top, isFramed ? 8 : 0)
    }
}
