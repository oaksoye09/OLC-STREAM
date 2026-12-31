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
            .overlay { shape.fill(.tint).opacity(isSelected ? 0.14 : 0) }
            .overlay { shape.strokeBorder(.primary.opacity(isSelected ? 0 : 0.14), lineWidth: 1) }
            .overlay { shape.strokeBorder(.tint, lineWidth: 1.5).opacity(isSelected ? 1 : 0) }
            // Çerçeve bir karttan ötekine yumuşak geçer. Yalnızca renk canlanır, satırlar yerinden oynamaz.
            .animation(.easeInOut(duration: 0.25), value: isSelected)
    }
}

/// Her biri kendi çerçevesinde duran kanal satırları.
struct ChannelCards: View {
    let channels: [MediaItem]
    /// Kanal kimliğine göre adın altında yazan açıklama.
    var details: [String: String] = [:]

    var body: some View {
        ForEach(channels) { FramedChannel(channel: $0, detail: details[$0.id]) }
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

extension EnvironmentValues {
    /// Satır bir kartın içinde. Kenar boşluğunu dokunulan düğme kendisi taşır.
    @Entry var isInCard = false
}

/// Kartın boşluklarını düğmenin içine alır, böylece kartın her yeri dokunmaya yanıt verir.
struct CardSpace: ViewModifier {
    @Environment(\.isInCard) private var isInCard

    func body(content: Content) -> some View {
        if isInCard {
            content
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.horizontal, FramedCard.inset + 14)
                .contentShape(.rect)
        } else {
            content.contentShape(.rect)
        }
    }
}

/// Liste satırının düğmesi. Basıldığı hemen belli olur.
struct CardRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(CardSpace())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
    }
}

extension View {
    /// Karttaki düğme `CardRowStyle` kullanmalıdır, boşlukları o verir.
    func channelCard(isSelected: Bool) -> some View {
        environment(\.isInCard, true)
            .listRowInsets(EdgeInsets())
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
