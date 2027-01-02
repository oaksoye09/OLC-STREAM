import StreamCore
import SwiftUI

extension EnvironmentValues {
    /// Kanal yeni sayfada değil, bulunulan listenin üstünde açılacaksa bunu yapan işlem.
    @Entry var opensChannelHere: (@MainActor @Sendable (MediaItem) -> Void)?
    /// Radyo çalmaya başlayınca listenin üstündeki kanalı kapatan işlem.
    @Entry var closesChannelHere: (@MainActor @Sendable () -> Void)?
    /// Listenin üstünde açık olan kanal.
    @Entry var channelHere: String?
}

/// İçeriğe dokununca açar: kanalı listenin üstünde, ötekileri kendi sayfasında.
struct MediaLink<Label: View>: View {
    @Environment(\.opensChannelHere) private var opensHere
    let item: MediaItem
    /// Liste satırında düğmenin yazısı uygulamanın rengine boyanmasın.
    var isRow = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        if item.kind == .live, let opensHere {
            let button = Button { opensHere(item) } label: { label().contentShape(.rect) }
            if isRow { button.buttonStyle(CardRowStyle()) } else { button }
        } else {
            NavigationLink(value: item) { label().modifier(CardSpace()) }
        }
    }
}

struct MediaRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem
    /// Adın altındaki açıklama, örneğin oynayan film.
    var detail: String?

    var body: some View {
        MediaLink(item: item, isRow: true) {
            HStack(spacing: 12) {
                Artwork(item: item)
                    .frame(width: 48, height: item.kind == .live ? 48 : 72)
                    .clipShape(.rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.shownName).lineLimit(2)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                    SourceLabel(item: item)
                }
                Spacer(minLength: 0)
                if item.id == channelHere {
                    Image(systemName: "play.circle.fill")
                        .foregroundStyle(.tint)
                        .accessibilityLabel(tr("Şu an açık"))
                }
                if model.isFavorite(item) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(tr("Favori"))
                }
            }
        }
        .swipeActions {
            FavoriteButton(item: item).tint(.gray)
        }
        .modifier(RowMenu(item: item))
    }
}

/// Kanalda ön izleme açılır, film ve dizide yalnızca favori seçeneği.
struct RowMenu: ViewModifier {
    let item: MediaItem

    func body(content: Content) -> some View {
        if item.kind == .live {
            content.channelPreview(item)
        } else {
            content.contextMenu { FavoriteButton(item: item) }
        }
    }
}

struct PosterCell: View {
    let item: MediaItem

    var body: some View {
        NavigationLink(value: item) {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Artwork(item: item) }
                    .cardShape()
                Text(item.shownName)
                    .font(.caption)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                SourceLabel(item: item, isStacked: true)
            }
        }
        .buttonStyle(.card)
        .contextMenu { FavoriteButton(item: item) }
    }
}

/// Birden fazla hesap varken içeriğin hangilerinde bulunduğu.
struct SourceLabel: View {
    private static let limit = 4

    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// Dar afişlerde adlar alt alta yazılır.
    var isStacked = false

    var body: some View {
        let names = model.sourceNames(of: item)
        if !names.isEmpty {
            Group {
                if isStacked {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(names.prefix(Self.limit), id: \.self) { Text($0).lineLimit(1) }
                        if names.count > Self.limit { Text(tr("+\(names.count - Self.limit) hesap daha")) }
                    }
                } else {
                    Text(names.joined(separator: " · ")).lineLimit(2)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.tint)
        }
    }
}

/// Kendiliğinden değişen kartlarda oynayan yayının hesabı ve kategorisi.
struct PlayingSourceLabel: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let category = model.catalog(of: item.kind)?.section(id: item.categoryID)?.category.name
        let names = [model.sourceName(of: item), category].compactMap(\.self)
        if !names.isEmpty {
            Label(names.joined(separator: " · "), systemImage: "antenna.radiowaves.left.and.right")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.tint)
                .lineLimit(1)
        }
    }
}

struct FavoriteButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let isFavorite = model.isFavorite(item)
        Button(
            isFavorite ? tr("Favorilerden çıkar") : tr("Favorilere ekle"),
            systemImage: isFavorite ? "star.slash" : "star"
        ) {
            model.toggleFavorite(item)
        }
    }
}

/// Afiş veya kanal logosu. Görsel yoksa adın ilk harfi gösterilir.
struct Artwork: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let portrait = item.kind == .live ? ActorPortraits.shared.photos[item.name] : nil
        AsyncImage(
            url: portrait ?? Names.shared.match(of: item)?.poster ?? model.artworkURL(of: item), transaction: Transaction(animation: .easeOut(duration: 0.25))
        ) { phase in
            if let image = phase.image {
                image.resizable()
                    .aspectRatio(contentMode: item.kind == .live && portrait == nil ? .fit : .fill)
            } else {
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .background(.tint.opacity(0.18))
                    .overlay {
                        Text(item.shownName.prefix(1).uppercased(with: Locale(identifier: "tr_TR")))
                            .font(.title2.bold())
                            .foregroundStyle(.tint)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Bir öğeye dokununca açılacak ekranlar.
    func mediaDestinations() -> some View {
        navigationDestination(for: MediaItem.self) { item in
            switch item.kind {
            case .live: LivePlayerView(item: item)
            case .movie: MovieView(item: item).opensFromCard()
            case .series: SeriesView(item: item).opensFromCard()
            }
        }
        .navigationDestination(for: PlayRequest.self) { request in
            VideoScreen(request: request)
        }
        .navigationDestination(for: TrafficCamera.self) { CameraPhoto(camera: $0) }
        .navigationDestination(for: TitleInfo.self) { TitleView(title: $0).opensFromCard() }
        .navigationDestination(for: Performer.self) { ActorView(actor: $0) }
        .navigationDestination(for: WatchRequest.self) { WatchView(request: $0) }
        .navigationDestination(for: WebVideoList.self) { VideoListView(list: $0) }
        .navigationDestination(for: OpenChannelGroup.self) { OpenChannelList(group: $0) }
        .radioDestinations()
    }
}
