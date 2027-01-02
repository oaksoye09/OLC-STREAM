import StreamCore
import SwiftUI

extension EnvironmentValues {
    /// Rafın altındaki boşluk. Yığın değil raf bırakır, içeriği olmayan satır yer kaplamaz.
    @Entry var shelfGap: CGFloat = 0
}

/// Ana sayfanın alt alta rafları.
struct ShelfStack<Content: View>: View {
    static var gap: CGFloat { 28 }

    @ViewBuilder let content: Content

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) { content }.environment(\.shelfGap, Self.gap)
    }
}

/// Yana kaydırılan, başlıklı içerik sırası.
struct Shelf<Accessory: View, Content: View>: View {
    @Environment(\.shelfGap) private var gap
    let title: String
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
                    .font(.subheadline.weight(.medium))
                    .glassButton()
                    .controlSize(.small)
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) { content }
                    .scrollTargetLayout()
                    .padding(.horizontal)
            }
            // Kartların gölgesi kesilmez.
            .scrollClipDisabled()
            .scrollTargetBehavior(.viewAligned)
        }
        .padding(.bottom, gap)
    }
}

extension Shelf where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

/// Başlıklı, sade satır listesi.
struct RowGroup<Accessory: View, Content: View>: View {
    let title: String
    /// Başlığın sağındaki yuvarlak düğmeler.
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.medium))
                    .glassButton()
                    .controlSize(.small)
            }
            .padding(.leading, 34)
            .padding(.trailing)
            LazyVStack(spacing: 0) { content }
                // Son satırın altındaki çizgi kutunun dışında kalır.
                .padding(.bottom, -0.5)
                .clipped()
                .buttonStyle(.row)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 26))
                .clipShape(.rect(cornerRadius: 26))
                .padding(.horizontal)
        }
    }
}

extension RowGroup where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

struct GroupRow<Value: Hashable>: View {
    let title: String
    var symbol: String?
    let count: Int
    let value: Value

    var body: some View {
        NavigationLink(value: value) { RowLabel(title: title, symbol: symbol, count: count) }
    }
}

/// `RowGroup` içindeki satırın görünümü: ad, varsa sayı ve ok.
struct RowLabel: View {
    let title: String
    var symbol: String?
    var count: Int?

    var body: some View {
        HStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.tint).frame(width: 30).accessibilityHidden(true) }
            Text(title).multilineTextAlignment(.leading)
            Spacer()
            if let count { Text(count, format: .number).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 52)
        .contentShape(.rect)
        // Satır yatay dizildiği için Divider burada dikey çizilir.
        .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5).padding(.leading, symbol == nil ? 18 : 58) }
    }
}

/// Canlı kanalın küçük kartı.
struct ChannelCard: View {
    let item: MediaItem

    var body: some View {
        MediaLink(item: item) {
            VStack(spacing: 6) {
                Artwork(item: item)
                    .frame(width: 92, height: 92)
                    .background(Color(.secondarySystemBackground))
                    .cardShape(22)
                Text(item.shownName)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(width: 92)
        }
        .buttonStyle(.card)
        .channelPreview(item)
    }
}
