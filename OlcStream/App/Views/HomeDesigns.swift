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

/// Rafın tamamını açar.
private struct BlockLink<Label: View>: View {
    let block: HomeBlock
    @ViewBuilder let label: Label

    var body: some View {
        if let page = block.page {
            NavigationLink(value: page) { label }
        } else {
            Button { block.open?() } label: { label }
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

/// Ekranın tepesinden başlayan büyük afiş, sayfanın geri kalanı o afişin renginde.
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
        return Array((block?.items ?? []).filter { $0.kind != .live && model.artworkURL(of: $0) != nil }.prefix(6))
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
                .padding(.vertical, 20)
            }
        }
        .ignoresSafeArea(.container, edges: covers.isEmpty ? [] : .top)
        .refreshable { await refresh() }
        .background { page.ignoresSafeArea() }
        .task(id: current?.id) {
            guard let current, let url = model.artworkURL(of: current), let color = await PosterColor.find(at: url) else { return }
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { tint = color } }
        }
    }

    private var page: Color { tint.mix(with: .black, amount: 0.25) }

    private func carousel(_ covers: [MediaItem], current: MediaItem?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(covers) { cover($0).containerRelativeFrame(.horizontal) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .aspectRatio(0.64, contentMode: .fit)
        .frame(maxHeight: 720)
        .overlay(alignment: .bottom) {
            PageDots(count: covers.count, index: covers.firstIndex { $0.id == current?.id } ?? 0).padding(.bottom, 10)
        }
    }

    private func cover(_ item: MediaItem) -> some View {
        NavigationLink(value: item) {
            Color.clear
                .overlay(alignment: .top) { Artwork(item: item) }
                .clipped()
                .overlay { LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, page], startPoint: .top, endPoint: .bottom) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { CoverButtons(item: item) }
    }
}

/// Afişin altındaki ad, puan, oynatma ve favori düğmeleri.
private struct CoverButtons: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let isFavorite = model.isFavorite(item)
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(item.shownName).lineLimit(2).multilineTextAlignment(.center)
                if let rating = item.rating, rating > 0 {
                    Label(rating.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
                        .labelStyle(.titleAndIcon)
                        .fixedSize()
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: 4)
            HStack(spacing: 12) {
                play
                Button { model.toggleFavorite(item) } label: {
                    Image(systemName: isFavorite ? "checkmark" : "plus")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.white.opacity(0.22), in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? tr("Favorilerden çıkar") : tr("Favorilere ekle"))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
    }

    /// Dizide hangi bölümün açılacağı dizinin sayfasında belli olur.
    @ViewBuilder
    private var play: some View {
        if item.kind == .movie {
            let film = model.preferredVariant(of: item)
            NavigationLink(value: PlayRequest(title: film.shownName, video: .movie(film))) { playLabel(tr("Oynat"), "play.fill") }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: item) { playLabel(tr("Detaylar"), "info.circle.fill") }.buttonStyle(.plain)
        }
    }

    private func playLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: 420)
            .frame(height: 48)
            .background(.white, in: .capsule)
            .contentShape(.capsule)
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

// MARK: - Hesap

/// Sunucuya her kaydırışta yeniden sorulmasın diye yanıt on dakika saklanır.
@MainActor
private enum AccountReports {
    static var found: [UUID: (report: AppModel.AccountReport, date: Date, refreshes: Int)] = [:]
}

/// Halkada kalan süre, yanında gün ve izleyen cihaz sayısı. Bir yıldan uzun süre tam halkadır.
private struct AccountRing: View {
    @Environment(AppModel.self) private var model
    let source: Source
    let refreshes: Int
    let size: CGFloat
    @State private var report: AppModel.AccountReport?
    @State private var hasFailed = false

    private var days: Int? {
        report?.status.expiry.map { max(0, Calendar.current.dateComponents([.day], from: .now, to: $0).day ?? 0) }
    }

    private var text: String {
        if hasFailed { return tr("Yanıt vermiyor") }
        guard let report else { return tr("Bakılıyor") }
        guard let expiry = report.status.expiry, let days else { return tr("Süresiz") }
        return expiry < .now ? tr("Süresi doldu") : tr("\(days) gün kaldı")
    }

    private var part: Double {
        if report == nil { return 0 }
        return days.map { min(1, Double($0) / 365) } ?? 1
    }

    var body: some View {
        HStack(spacing: size * 0.22) {
            ZStack {
                Circle().stroke(.fill, lineWidth: size * 0.11)
                Circle()
                    .trim(from: 0, to: part)
                    .stroke((days ?? 99) < 7 ? Color.orange : Color.green, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: size * 0.86, height: size * 0.86)
            VStack(alignment: .leading, spacing: 1) {
                Text(source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(text)
                    .font(size > 50 ? .title2.bold() : size > 36 ? .headline : .subheadline.bold())
                    .foregroundStyle(hasFailed ? Color.red : Color.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let most = report?.status.maxConnections {
                    Label("\(report?.status.activeConnections ?? 0)/\(most)", systemImage: "person.2.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(tr("İzleyen cihaz \(report?.status.activeConnections ?? 0) / \(most)"))
                }
            }
            .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Color.primary)
        .task(id: refreshes) { await load() }
    }

    private func load() async {
        if let known = AccountReports.found[source.id], known.refreshes == refreshes, known.date.timeIntervalSinceNow > -600 {
            report = known.report
            return
        }
        do {
            let found = try await model.accountReport(of: source)
            AccountReports.found[source.id] = (found, .now, refreshes)
            report = found
            hasFailed = false
        } catch {
            if !Task.isCancelled { hasFailed = true }
        }
    }
}

// MARK: - Pano

/// Her raf bir kutu. Afişli raflar boydan boya, ötekiler yan yana iki kutu.
private struct HomeBoard<Extra: View>: View {
    let blocks: [HomeBlock]
    let refresh: @MainActor () async -> Void
    let extra: Extra

    private struct Line: Identifiable {
        let id: String
        let blocks: [HomeBlock]
    }

    /// Yanına kutu gelmeyen yarım kutu genişler, boşluk kalmaz.
    private var lines: [Line] {
        var result: [Line] = []
        var waiting: HomeBlock?
        for block in blocks {
            if block.isWide {
                if let half = waiting { result.append(Line(id: half.id, blocks: [half])) }
                waiting = nil
                result.append(Line(id: block.id, blocks: [block]))
            } else if let half = waiting {
                result.append(Line(id: half.id, blocks: [half, block]))
                waiting = nil
            } else {
                waiting = block
            }
        }
        if let half = waiting { result.append(Line(id: half.id, blocks: [half])) }
        return result
    }

    var body: some View {
        let colors = self.colors
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(line.blocks) { BoardBox(block: $0, isAlone: line.blocks.count == 1, style: colors[$0.id] ?? .plain) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
            LazyVStack(alignment: .leading, spacing: 28) { extra }.padding(.bottom)
        }
        .refreshable { await refresh() }
        .background { BoardStyle.backdrop.ignoresSafeArea() }
        .task { if blocks.contains(where: { !$0.platforms.isEmpty }) { await PlatformIcons.shared.refresh() } }
    }

    /// Türler sırayla renklenir, öteki kutular düz kalır.
    private var colors: [String: BoardStyle] {
        let order: [BoardStyle] = [.indigo, .green, .pink, .yellow]
        var result: [String: BoardStyle] = [:]
        for (index, block) in blocks.filter(\.isGenre).enumerated() { result[block.id] = order[index % order.count] }
        return result
    }
}

enum BoardStyle {
    case plain, green, yellow, pink, indigo

    static let backdrop = Color(.systemGroupedBackground)

    var color: Color {
        switch self {
        case .plain: Color(.secondarySystemGroupedBackground)
        case .green: Color(red: 0.13, green: 0.36, blue: 0.25)
        case .yellow: Color(red: 0.96, green: 0.8, blue: 0.35)
        case .pink: Color(red: 0.82, green: 0.3, blue: 0.56)
        case .indigo: Color(red: 0.16, green: 0.24, blue: 0.68)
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
    /// Satırı tek başına dolduran kutuda dört simge yan yana durur, yarım kutuda ikişer ikişer.
    let isAlone: Bool
    let style: BoardStyle

    private var icons: [GridItem] {
        Array(repeating: GridItem(.flexible(maximum: 130), spacing: 10), count: isAlone ? 4 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BlockLink(block: block) {
                HStack(spacing: 6) {
                    Text(block.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if block.isWide { Text(tr("\(block.items.count) içerik")).font(.caption).opacity(0.6).fixedSize() }
                }
                .foregroundStyle(style.text)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            content
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, minHeight: block.isGenre ? 140 : block.isWide ? 0 : 196, maxHeight: .infinity, alignment: .top)
        .background(style.color)
        .cardShape(22)
    }

    @ViewBuilder
    private var content: some View {
        if block.isWide {
            HStack(alignment: .top, spacing: 8) {
                ForEach(block.items.prefix(4)) { poster($0) }
                // Dörtten az afiş varsa kalanlar büyümez.
                ForEach(0..<max(0, 4 - block.items.count), id: \.self) { _ in Color.clear.aspectRatio(2 / 3, contentMode: .fit) }
            }
        } else if block.isGenre {
            HStack(spacing: 8) { ForEach(block.items.prefix(2)) { poster($0).frame(width: 56) } }
        } else if !block.titles.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(block.titles.prefix(6).enumerated()), id: \.element.id) { place in
                    NumberedLine(title: place.element, number: place.offset + 1)
                }
            }
        } else if let source = block.accounts.first {
            Spacer(minLength: 0)
            BlockLink(block: block) { AccountRing(source: source, refreshes: block.refreshes, size: 44) }.buttonStyle(.plain)
        } else {
            LazyVGrid(columns: icons, alignment: .leading, spacing: 10) {
                ForEach(block.platforms.prefix(4), id: \.self) { platform in
                    NavigationLink(value: HomeView.Page.platform(platform)) {
                        PlatformPicture(platform: platform).aspectRatio(1, contentMode: .fit).cardShape(14)
                    }
                    .buttonStyle(.card)
                }
                ForEach(block.items.prefix(4)) { item in
                    MediaLink(item: item) {
                        BlockPicture(item: item).aspectRatio(1, contentMode: .fit).cardShape(14)
                    }
                    .buttonStyle(.card)
                    .accessibilityLabel(item.shownName)
                }
            }
        }
    }

    private func poster(_ item: MediaItem) -> some View {
        MediaLink(item: item) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay { BlockPicture(item: item) }.cardShape(10)
        }
        .buttonStyle(.card)
        .accessibilityLabel(item.shownName)
        .contextMenu { FavoriteButton(item: item) }
    }
}

/// Sıra numarası, küçük afiş ve ad.
private struct NumberedLine: View {
    let title: TitleInfo
    let number: Int

    var body: some View {
        NavigationLink(value: title) {
            HStack(spacing: 8) {
                Text(number, format: .number).font(.title3.bold()).foregroundStyle(.blue).frame(width: 18)
                TitlePoster(title: title).frame(width: 32, height: 46).clipShape(.rect(cornerRadius: 6))
                Text(title.name).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.primary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sayfa

/// Yana kaydırdıkça bir sonraki raf. Üstte rafların adı büyük yazar, her sayfanın rengi başkadır.
private struct HomePages<Extra: View>: View {
    private static var extraID: String { "eklentiler" }
    private static var colors: [Color] {
        [
            Color(red: 0.14, green: 0.16, blue: 0.22), Color(red: 0.03, green: 0.2, blue: 0.5),
            Color(red: 0.05, green: 0.32, blue: 0.18), Color(red: 0.25, green: 0.12, blue: 0.45),
            Color(red: 0.1, green: 0.24, blue: 0.13), Color(red: 0.42, green: 0.07, blue: 0.09),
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
        VStack(spacing: 8) {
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
                HStack(spacing: 20) {
                    ForEach(blocks) { tab($0.title, id: $0.id, isShown: $0.id == current) }
                    if hasExtra { tab(tr("Öneriler"), id: Self.extraID, isShown: current == Self.extraID) }
                }
                .padding(.horizontal)
            }
            .onChange(of: current) { withAnimation { reader.scrollTo("sekme-\(current)", anchor: .leading) } }
        }
    }

    private func tab(_ title: String, id: String, isShown: Bool) -> some View {
        Button { withAnimation { shown = id } } label: {
            Text(title)
                .font(.title.bold())
                .foregroundStyle(.white.opacity(isShown ? 1 : 0.35))
                .fixedSize()
                .frame(minHeight: 46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id("sekme-\(id)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

private struct BigShelf: View {
    let block: HomeBlock
    let refresh: @MainActor () async -> Void

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)] }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if block.items.first?.kind == .live {
                    LazyVStack(spacing: 0) { ForEach(block.items) { ChannelLine(item: $0) } }
                } else if !block.accounts.isEmpty {
                    LazyVStack(spacing: 12) { ForEach(block.accounts) { account($0) } }
                } else {
                    LazyVGrid(columns: columns, spacing: 16) { cells }
                }
                if block.platforms.isEmpty {
                    BlockLink(block: block) { Text(tr("Tümünü gör")) }.font(.headline).glassButton().padding(.vertical, 8)
                }
            }
            .padding(.horizontal)
        }
        .refreshable { await refresh() }
    }

    @ViewBuilder
    private var cells: some View {
        ForEach(block.items) { PosterCell(item: $0) }
        ForEach(Array(block.titles.enumerated()), id: \.element.id) { place in
            TitleCard(title: place.element, number: place.offset + 1)
        }
        ForEach(block.platforms, id: \.self) { platform in
            NavigationLink(value: HomeView.Page.platform(platform)) {
                PlatformPicture(platform: platform).aspectRatio(1, contentMode: .fit).cardShape(22)
            }
            .buttonStyle(.card)
        }
    }

    private func account(_ source: Source) -> some View {
        BlockLink(block: block) {
            AccountRing(source: source, refreshes: block.refreshes, size: 64)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.white.opacity(0.09))
                .cardShape(20)
        }
        .buttonStyle(.card)
    }
}

/// Logo, kanal, şimdiki program ve bitiş saati.
private struct ChannelLine: View {
    let item: MediaItem

    var body: some View {
        ProgrammeRow(item: item) { now, _ in
            MediaLink(item: item) {
                HStack(spacing: 12) {
                    ChannelLogo(item: item, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.shownName).font(.body.weight(.semibold)).lineLimit(1)
                        if let now { Text(now.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let now { Text(Programme.hour(now.end)).font(.subheadline).foregroundStyle(.secondary) }
                }
                .foregroundStyle(Color.primary)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu { FavoriteButton(item: item) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5) }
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
                            .accessibilityHint(tr("Rafı büyütür"))
                    }
                    Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5)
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
            HStack {
                Text(block.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Spacer()
                Text(block.count, format: .number).font(.caption).foregroundStyle(.secondary)
            }
            // Taşan resimler ekranın kenarında kesilir.
            Color.clear
                .frame(height: block.isPosters ? 68 : 46)
                .overlay(alignment: .leading) { ThinPictures(block: block).fixedSize() }
        }
        .padding(.leading)
        .padding(.trailing)
        .padding(.vertical, 12)
        .clipped()
        .contentShape(.rect)
    }

    private func wide(_ block: HomeBlock) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            BlockLink(block: block) {
                HStack {
                    Text(block.title).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Text(block.count, format: .number).font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Rafın tamamını açar"))
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) { WidePictures(block: block) }
                    .scrollTargetLayout()
                    .padding(.horizontal)
            }
            .scrollTargetBehavior(.viewAligned)
        }
        .padding(.top, 8)
        .padding(.bottom, 16)
        .background(.white.opacity(0.05))
    }
}

/// İnce rafın küçük resimleri.
private struct ThinPictures: View {
    let block: HomeBlock

    var body: some View {
        HStack(spacing: 8) {
            ForEach(block.platforms.prefix(12), id: \.self) { picture(PlatformPicture(platform: $0), width: 46, height: 46) }
            ForEach(block.items.prefix(12)) { picture(BlockPicture(item: $0), width: 46, height: $0.kind == .live ? 46 : 68) }
            ForEach(Array(block.titles.prefix(12).enumerated()), id: \.element.id) { place in
                picture(TitlePoster(title: place.element), width: 46, height: 68).overlay(alignment: .bottomLeading) {
                    Text(place.offset + 1, format: .number)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 3)
                        .padding(4)
                }
            }
            ForEach(block.accounts.prefix(4)) { AccountRing(source: $0, refreshes: block.refreshes, size: 36).padding(.trailing, 12) }
        }
    }

    private func picture(_ content: some View, width: CGFloat, height: CGFloat) -> some View {
        content.frame(width: width, height: height).clipShape(.rect(cornerRadius: 8))
    }
}

/// Açık rafın büyük kartları.
private struct WidePictures: View {
    let block: HomeBlock

    var body: some View {
        ForEach(block.platforms, id: \.self) { platform in
            NavigationLink(value: HomeView.Page.platform(platform)) {
                VStack(spacing: 6) {
                    PlatformPicture(platform: platform).frame(width: 104, height: 104).cardShape(22)
                    Text(platform.rawValue).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(width: 104)
            }
            .buttonStyle(.card)
        }
        ForEach(block.items) { item in
            if item.kind == .live { ChannelCard(item: item) } else { PosterCell(item: item).posterWidth() }
        }
        ForEach(Array(block.titles.enumerated()), id: \.element.id) { place in
            TitleCard(title: place.element, number: place.offset + 1).posterWidth()
        }
        ForEach(block.accounts) { source in
            BlockLink(block: block) {
                AccountRing(source: source, refreshes: block.refreshes, size: 52)
                    .padding(14)
                    .background(.white.opacity(0.08))
                    .cardShape(18)
            }
            .buttonStyle(.card)
        }
    }
}
