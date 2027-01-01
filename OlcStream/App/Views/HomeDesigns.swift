import StreamCore
import SwiftUI

/// Seçilen tasarımla ana sayfa. Altına eklenti satırları gelebilir.
struct HomeDesigned<Rows: View, Extra: View>: View {
    let design: HomeDesign
    let blocks: [HomeBlock]
    let hasExtra: Bool
    let refresh: @MainActor () async -> Void
    /// Standart görünümün rafları, Kapak'ta afişin altında kullanılır.
    @ViewBuilder let rows: Rows
    @ViewBuilder let extra: Extra

    var body: some View {
        switch design {
        case .cover: HomeCover(blocks: blocks, refresh: refresh, rows: rows, extra: extra)
        case .board: HomeBoard(blocks: blocks, refresh: refresh, extra: extra)
        case .strip: HomeStrip(blocks: blocks, refresh: refresh, extra: extra)
        case .page, .standard: HomePages(blocks: blocks, hasExtra: hasExtra, refresh: refresh, extra: extra)
        }
    }
}

/// Filmde afiş kartı doldurur, kanalda logo kırpılmadan sığar.
private struct BlockPicture: View {
    let item: MediaItem

    var body: some View {
        if item.kind == .live {
            Artwork(item: item).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background(.fill.tertiary)
        } else {
            Color.clear.overlay { Artwork(item: item) }.clipped()
        }
    }
}

private struct PlatformPicture: View {
    let platform: Platform

    var body: some View {
        AsyncImage(url: PlatformIcons.shared.urls[platform.rawValue]) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Text(platform.rawValue)
                    .font(.caption.bold())
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.fill.tertiary)
            }
        }
        .accessibilityLabel(platform.rawValue)
    }
}

// MARK: - Kapak

/// Büyük afiş üstte, sayfanın geri kalanı o afişin renginde.
private struct HomeCover<Rows: View, Extra: View>: View {
    private static var start: Color { Color(red: 0.16, green: 0.07, blue: 0.1) }

    @Environment(AppModel.self) private var model
    let blocks: [HomeBlock]
    let refresh: @MainActor () async -> Void
    let rows: Rows
    let extra: Extra
    @State private var shown: String?
    @State private var tint = Self.start

    /// Kanalların büyük afişi olmaz.
    private var covers: [MediaItem] {
        let block = blocks.first { block in block.items.contains { $0.kind != .live } }
        return Array((block?.items ?? []).filter { $0.kind != .live && model.artworkURL(of: $0) != nil }.prefix(8))
    }

    var body: some View {
        let covers = self.covers
        let current = covers.first { $0.id == shown } ?? covers.first
        ScrollView {
            VStack(spacing: 0) {
                if !covers.isEmpty { carousel(covers, current: current) }
                LazyVStack(alignment: .leading, spacing: 28) {
                    rows
                    extra
                }
                .padding(.vertical, 24)
                .background(tint.mix(with: .black, amount: 0.35), in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                .padding(.top, covers.isEmpty ? 0 : -26)
            }
        }
        .refreshable { await refresh() }
        .background { tint.mix(with: .black, amount: 0.35).ignoresSafeArea() }
        .task(id: current?.id) {
            guard let current, let url = model.artworkURL(of: current), let color = await PosterColor.find(at: url) else { return }
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { tint = color } }
        }
    }

    private func carousel(_ covers: [MediaItem], current: MediaItem?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(covers) { item in
                    NavigationLink(value: item) { cover(item) }
                        .buttonStyle(.plain)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .aspectRatio(0.8, contentMode: .fit)
        .frame(maxHeight: 640)
        .overlay(alignment: .bottom) {
            PageDots(count: covers.count, index: covers.firstIndex { $0.id == current?.id } ?? 0).padding(.bottom, 36)
        }
    }

    private func cover(_ item: MediaItem) -> some View {
        Color.clear
            .overlay(alignment: .top) { Artwork(item: item) }
            .clipped()
            .overlay { LinearGradient(colors: [.clear, .clear, tint], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottom) {
                VStack(spacing: 14) {
                    Text(item.shownName)
                        .font(.title.bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                    Label("Aç", systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 170, height: 46)
                        .background(.white, in: .capsule)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 58)
            }
            .contentShape(.rect)
    }
}

private extension Color {
    /// iOS 17'de de çalışan karışım.
    func mix(with other: Color, amount: Double) -> Color {
        var a: (CGFloat, CGFloat, CGFloat) = (0, 0, 0), b: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(self).getRed(&a.0, green: &a.1, blue: &a.2, alpha: nil)
        UIColor(other).getRed(&b.0, green: &b.1, blue: &b.2, alpha: nil)
        func part(_ x: CGFloat, _ y: CGFloat) -> Double { Double(x) * (1 - amount) + Double(y) * amount }
        return Color(red: part(a.0, b.0), green: part(a.1, b.1), blue: part(a.2, b.2))
    }
}

/// Kaçıncı sayfada olunduğu. Sayfa çoksa yalnızca yakındakiler görünür.
private struct PageDots: View {
    let count: Int
    let index: Int

    var body: some View {
        let first = max(0, min(index - 3, count - 7))
        HStack(spacing: 6) {
            ForEach(first..<min(count, first + 7), id: \.self) { page in
                Capsule()
                    .fill(.white.opacity(page == index ? 1 : 0.4))
                    .frame(width: page == index ? 18 : 6, height: 6)
            }
        }
        .animation(.snappy, value: index)
        .accessibilityHidden(true)
    }
}

// MARK: - Pano

/// Her raf bir kutu. Dokununca rafın tamamı açılır.
private struct HomeBoard<Extra: View>: View {
    let blocks: [HomeBlock]
    let refresh: @MainActor () async -> Void
    let extra: Extra

    private struct Line: Identifiable {
        let id: Int
        let blocks: [HomeBlock]
        let styles: [BoardStyle]
        let spans: [Int]
        var height: CGFloat { styles.contains(.picture) ? 210 : 132 }
    }

    /// Yedi kutuluk düzen: büyük resim ve uzun kutu, üç renkli, geniş ve mor.
    private var lines: [Line] {
        let layout: [([BoardStyle], [Int])] = [
            ([.picture, .plain], [2, 1]), ([.green, .yellow, .pink], [1, 1, 1]), ([.plain, .indigo], [2, 1]),
        ]
        var result: [Line] = []
        var left = blocks[...]
        while !left.isEmpty {
            let (styles, spans) = layout[result.count % layout.count]
            let row = Array(left.prefix(styles.count))
            left = left.dropFirst(row.count)
            // Son satır eksikse kutular genişler, boşluk kalmaz.
            let widths = row.count == styles.count ? spans : row.count == 1 ? [3] : [2, 1]
            result.append(Line(id: result.count, blocks: row, styles: styles, spans: widths))
        }
        return result
    }

    var body: some View {
        ScrollView {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(lines) { line in
                    GridRow {
                        ForEach(Array(line.blocks.enumerated()), id: \.element.id) { index, block in
                            NavigationLink(value: block.page) { BoardBox(block: block, style: line.styles[index]) }
                                .buttonStyle(.card)
                                .frame(height: line.height)
                                .gridCellColumns(line.spans[index])
                        }
                    }
                }
            }
            .padding()
            LazyVStack(alignment: .leading, spacing: 28) { extra }.padding(.bottom)
        }
        .refreshable { await refresh() }
        .background { BoardStyle.backdrop.ignoresSafeArea() }
        .task { if blocks.contains(where: { !$0.platforms.isEmpty }) { await PlatformIcons.shared.refresh() } }
    }
}

enum BoardStyle {
    case picture, plain, green, yellow, pink, indigo

    static let backdrop = Color(.systemGroupedBackground)

    var color: Color {
        switch self {
        case .picture: .black
        case .plain: Color(.secondarySystemGroupedBackground)
        case .green: Color(red: 0.13, green: 0.36, blue: 0.25)
        case .yellow: Color(red: 0.96, green: 0.8, blue: 0.35)
        case .pink: Color(red: 0.82, green: 0.3, blue: 0.56)
        case .indigo: Color(red: 0.28, green: 0.21, blue: 0.79)
        }
    }

    var text: Color {
        switch self {
        case .plain: .primary
        case .yellow: .black
        default: .white
        }
    }
}

private struct BoardBox: View {
    let block: HomeBlock
    let style: BoardStyle

    var body: some View {
        style.color
            .overlay {
                if style == .picture, let first = block.items.first {
                    BlockPicture(item: first)
                    LinearGradient(colors: [.black.opacity(0.65), .clear, .clear], startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay(alignment: .bottomTrailing) { if style != .picture || block.items.isEmpty { pictures } }
            .overlay(alignment: .topLeading) {
                Text(block.title)
                    .font(.headline)
                    .foregroundStyle(style.text)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.leading)
                    .padding(12)
            }
            .cardShape(22)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(block.title)
    }

    /// Kutunun köşesinde raftan iki resim.
    private var pictures: some View {
        HStack(spacing: -14) {
            ForEach(block.platforms.prefix(2), id: \.self) { platform in
                PlatformPicture(platform: platform).frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11))
            }
            ForEach(block.items.prefix(2)) { item in
                BlockPicture(item: item)
                    .frame(width: 46, height: item.kind == .live ? 46 : 68)
                    .background(.background)
                    .clipShape(.rect(cornerRadius: 9))
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        .padding(10)
    }
}

// MARK: - Sayfa

/// Yana kaydırdıkça bir sonraki raf, içindekiler büyük kartlarla.
private struct HomePages<Extra: View>: View {
    private static var extraID: String { "eklentiler" }
    private static var colors: [Color] {
        [
            SketchColor.maroon, Color(red: 0.08, green: 0.16, blue: 0.3), Color(red: 0.07, green: 0.22, blue: 0.19),
            Color(red: 0.2, green: 0.12, blue: 0.33), Color(red: 0.3, green: 0.17, blue: 0.07),
        ]
    }

    let blocks: [HomeBlock]
    let hasExtra: Bool
    let refresh: @MainActor () async -> Void
    let extra: Extra
    @State private var shown: String?

    var body: some View {
        let ids = blocks.map(\.id) + (hasExtra ? [Self.extraID] : [])
        let index = ids.firstIndex { $0 == shown } ?? 0
        VStack(spacing: 10) {
            tabs(current: ids.indices.contains(index) ? ids[index] : "")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(blocks) { BigShelf(block: $0, refresh: refresh).containerRelativeFrame(.horizontal) }
                    if hasExtra {
                        ScrollView { LazyVStack(alignment: .leading, spacing: 28) { extra } }
                            .containerRelativeFrame(.horizontal)
                            .id(Self.extraID)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $shown)
            PageDots(count: ids.count, index: index).padding(.bottom, 8)
        }
        .background { Self.colors[index % Self.colors.count].ignoresSafeArea().animation(.easeInOut, value: index) }
        .task { if blocks.contains(where: { !$0.platforms.isEmpty }) { await PlatformIcons.shared.refresh() } }
    }

    private func tabs(current: String) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(blocks) { tab($0.title, id: $0.id, isShown: $0.id == current) }
                    if hasExtra { tab("Öneriler", id: Self.extraID, isShown: current == Self.extraID) }
                }
                .padding(.horizontal)
            }
            .onChange(of: current) { withAnimation { reader.scrollTo("sekme-\(current)", anchor: .center) } }
        }
        .padding(.top, 8)
    }

    private func tab(_ title: String, id: String, isShown: Bool) -> some View {
        Button { withAnimation { shown = id } } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isShown ? .black : .white)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(.white.opacity(isShown ? 1 : 0.18), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .id("sekme-\(id)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

private struct BigShelf: View {
    let block: HomeBlock
    let refresh: @MainActor () async -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let first = block.items.first { BigCard(item: first, ratio: first.kind == .live ? 1.5 : 0.85) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(block.items.dropFirst()) { BigCard(item: $0, ratio: $0.kind == .live ? 1.2 : 2 / 3) }
                    ForEach(block.platforms, id: \.self) { platform in
                        NavigationLink(value: HomeView.Page.platform(platform)) {
                            PlatformPicture(platform: platform).aspectRatio(1, contentMode: .fit).cardShape(22)
                        }
                        .buttonStyle(.card)
                    }
                }
                if !block.items.isEmpty {
                    NavigationLink("Tümü", value: block.page).font(.headline).glassButton().padding(.vertical, 8)
                }
            }
            .padding(.horizontal)
        }
        .refreshable { await refresh() }
    }
}

private struct BigCard: View {
    let item: MediaItem
    let ratio: CGFloat

    var body: some View {
        MediaLink(item: item) {
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .overlay { BlockPicture(item: item) }
                .overlay { LinearGradient(colors: [.clear, .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    Text(item.shownName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                }
                .cardShape(22)
        }
        .buttonStyle(.card)
        .contextMenu { FavoriteButton(item: item) }
    }
}

// MARK: - Şerit

/// Raflar ince durur, dokunulan büyür.
private struct HomeStrip<Extra: View>: View {
    let blocks: [HomeBlock]
    let refresh: @MainActor () async -> Void
    let extra: Extra
    /// Boşsa ilk raf açıktır.
    @State private var opened: String?

    var body: some View {
        let open = blocks.contains { $0.id == opened } ? opened : blocks.first?.id
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(blocks) { block in
                    if block.id == open {
                        wide(block)
                    } else {
                        Button { withAnimation(.snappy) { opened = block.id } } label: { thin(block) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(block.title)
                            .accessibilityHint("Rafı büyütür")
                    }
                    Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5).padding(.horizontal)
                }
            }
            LazyVStack(alignment: .leading, spacing: 28) { extra }.padding(.vertical)
        }
        .refreshable { await refresh() }
        .sensoryFeedback(.selection, trigger: opened)
        .background { Color(white: 0.04).ignoresSafeArea() }
        .task { if blocks.contains(where: { !$0.platforms.isEmpty }) { await PlatformIcons.shared.refresh() } }
    }

    private func thin(_ block: HomeBlock) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(block.title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            // Taşan resimler ekranın kenarında kesilir.
            Color.clear
                .frame(height: 46)
                .overlay(alignment: .leading) {
                    HStack(spacing: 7) {
                        ForEach(block.platforms.prefix(12), id: \.self) { PlatformPicture(platform: $0).thinPicture() }
                        ForEach(block.items.prefix(12)) { BlockPicture(item: $0).thinPicture() }
                    }
                    .fixedSize()
                }
                .clipped()
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }

    private func wide(_ block: HomeBlock) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(block.title).font(.title2.bold()).foregroundStyle(.tint).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink("Tümü", value: block.page).font(.subheadline.weight(.medium)).glassButton().controlSize(.small)
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(block.platforms, id: \.self) { platform in
                        NavigationLink(value: HomeView.Page.platform(platform)) {
                            PlatformPicture(platform: platform).frame(width: 150, height: 150).cardShape(22)
                        }
                        .buttonStyle(.card)
                    }
                    ForEach(block.items) { item in
                        BigCard(item: item, ratio: item.kind == .live ? 1 : 0.72).frame(width: 170)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal)
            }
            .frame(height: block.platforms.isEmpty && block.items.first?.kind != .live ? 237 : 170)
            .scrollTargetBehavior(.viewAligned)
        }
        .padding(.vertical, 16)
    }
}

private extension View {
    func thinPicture() -> some View { frame(width: 34, height: 46).clipShape(.rect(cornerRadius: 7)) }
}
