import StreamCore
import SwiftUI

/// Seçilen tasarımla bir bölümün sayfası: kategoriler ve seçilen kategorinin içindekiler.
struct ScreenDesigned: View {
    let design: ScreenDesign
    let chips: [Chip]
    let selected: String
    let items: [MediaItem]
    let choose: (String) -> Void
    let arrange: () -> Void
    let openMultiScreen: (() -> Void)?
    let refresh: @MainActor () async -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isOverVideo) private var isOverVideo

    private var isLive: Bool { items.first?.kind == .live }
    private var title: String { chips.first { $0.id == selected }?.title ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            if design == .desk {
                desk
            } else {
                ChipStrip(chips: chips, selected: selected, choose: choose, arrange: arrange, openMultiScreen: openMultiScreen)
                // Başka kategoriye geçince liste baştan başlar.
                page.id(selected)
            }
        }
        .background { if !isOverVideo { design.backdrop.ignoresSafeArea() } }
        .environment(\.colorScheme, design.scheme ?? scheme)
        .foregroundStyle(Color.primary)
    }

    @ViewBuilder
    private var page: some View {
        switch design {
        case .stage:
            if isLive { StageChannels(items: items, refresh: refresh) } else { StageFilms(items: items, refresh: refresh) }
        case .magazine: MagazinePage(title: title, items: items, refresh: refresh)
        case .time:
            if isLive { TimeChannels(items: items, refresh: refresh) } else { TimeFilms(items: items, refresh: refresh) }
        case .mosaic: MosaicPage(items: items, refresh: refresh)
        case .desk, .standard: DeskList(items: items, refresh: refresh)
        }
    }

    private var desk: some View {
        HStack(spacing: 0) {
            DeskCategories(chips: chips, selected: selected, choose: choose, arrange: arrange, openMultiScreen: openMultiScreen)
                .frame(width: 124)
            Divider()
            DeskList(items: items, refresh: refresh).id(selected)
        }
    }
}

extension ScreenDesign {
    var backdrop: Color {
        switch self {
        case .stage: .black
        case .magazine: Color(red: 0.97, green: 0.95, blue: 0.91)
        case .time: Color(red: 0.03, green: 0.13, blue: 0.11)
        case .standard, .desk, .mosaic: Color(.systemBackground)
        }
    }
}

/// Film ve dizide kategoriler, yeni eklenenler, favoriler ve türler tek sırada.
struct FilmDesigned: View {
    @Environment(AppModel.self) private var model
    let design: ScreenDesign
    let kind: MediaKind
    let catalog: Catalog
    let sections: [Catalog.Section]
    let genres: [Catalog.GenreGroup]
    let arrange: () -> Void
    @State private var chosen = ""

    private static var newID: String { "yeni-eklenenler" }
    private static var favoritesID: String { "favoriler" }

    var body: some View {
        let favorites = model.favorites.filter { $0.kind == kind }
        let chips = self.chips(favorites)
        let selected = chips.contains { $0.id == chosen } ? chosen : chips.first?.id ?? ""
        ScreenDesigned(
            design: design, chips: chips, selected: selected, items: items(selected, favorites), choose: { chosen = $0 },
            arrange: arrange, openMultiScreen: nil, refresh: { await model.load(kind) })
    }

    private func chips(_ favorites: [MediaItem]) -> [Chip] {
        var chips: [Chip] = []
        if !catalog.newest.isEmpty { chips.append(Chip(id: Self.newID, title: "Yeni eklenenler", symbol: "sparkles")) }
        if !favorites.isEmpty { chips.append(Chip(id: Self.favoritesID, title: "Favoriler", symbol: "star.fill")) }
        chips += sections.filter { !$0.items.isEmpty }.map { Chip(id: $0.id, title: $0.category.shownName, count: $0.items.count) }
        return chips + genres.map { Chip(id: "tur-\($0.genre.rawValue)", title: $0.genre.rawValue, count: $0.items.count) }
    }

    private func items(_ id: String, _ favorites: [MediaItem]) -> [MediaItem] {
        if id == Self.newID { return catalog.newest }
        if id == Self.favoritesID { return favorites }
        if let section = sections.first(where: { $0.id == id }) { return section.items }
        return genres.first { "tur-\($0.genre.rawValue)" == id }?.items ?? []
    }
}

/// Filmde afiş kutuyu doldurur, kanalda logo kırpılmadan sığar.
private struct TilePicture: View {
    let item: MediaItem

    var body: some View {
        if item.kind == .live {
            Artwork(item: item).padding(6)
        } else {
            Color.clear.overlay { Artwork(item: item) }.clipped()
        }
    }
}

/// Tasarımların numaralı ve renkli satırları için sıra numarası.
private struct Numbered: Identifiable {
    let number: Int
    let item: MediaItem
    var id: String { item.id }

    static func list(_ items: [MediaItem]) -> [Numbered] {
        items.enumerated().map { Numbered(number: $0.offset, item: $0.element) }
    }
}

// MARK: - Sahne

/// Sayfayı kaplayan görüntünün sağında duran liste. Boş kalan yerde dokunuş görüntüye gider.
struct StagePanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { space in
            content
                .background(.black.opacity(0.45))
                .clipShape(.rect(cornerRadius: 24))
                .frame(width: min(300, space.size.width * 0.56), height: max(120, space.size.height - StageSpace.controls - StageSpace.info))
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, StageSpace.controls)
        }
    }
}

/// Açık kanalın resmi bulanık olarak arkayı kaplar, liste onun üstünde durur.
private struct StageChannels: View {
    @Environment(\.channelHere) private var channelHere
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    @Environment(\.isOverVideo) private var isOverVideo

    var body: some View {
        if isOverVideo {
            StagePanel {
                ScrollViewReader { proxy in
                    ScrollView { rows.padding(8) }
                        .refreshable { await refresh() }
                        .onAppear { channelHere.map { proxy.scrollTo($0, anchor: .center) } }
                }
            }
        } else {
            page
        }
    }

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in StageRow(item: item, isOpen: item.id == channelHere, isNarrow: isOverVideo) }
        }
    }

    private var page: some View {
        ScrollView {
            rows
            .padding(10)
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 26))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .refreshable { await refresh() }
        .background {
            if let open = items.first(where: { $0.id == channelHere }) {
                Color.clear
                    .overlay { Artwork(item: open).scaleEffect(2).blur(radius: 50).opacity(0.5) }
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct StageRow: View {
    let item: MediaItem
    let isOpen: Bool
    let isNarrow: Bool

    var body: some View {
        MediaLink(item: item) {
            HStack(spacing: isNarrow ? 8 : 12) {
                TilePicture(item: item).frame(width: isNarrow ? 34 : 40, height: 40)
                Text(item.shownName)
                    .font((isNarrow ? Font.subheadline : .body).weight(isOpen ? .bold : .medium))
                    .lineLimit(isNarrow ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOpen ? Color.black : Color.white)
            .padding(.horizontal, isNarrow ? 8 : 12)
            .frame(minHeight: 50)
            .background(.white.opacity(isOpen ? 1 : 0), in: .capsule)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// Her afiş bütün ekranı kaplar, yukarı kaydırınca sıradaki gelir.
private struct StageFilms: View {
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    MediaLink(item: item) { poster(item) }
                        .buttonStyle(.plain)
                        .modifier(RowMenu(item: item))
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .refreshable { await refresh() }
    }

    private func poster(_ item: MediaItem) -> some View {
        Color.clear
            .overlay { Artwork(item: item) }
            .clipped()
            .overlay { LinearGradient(colors: [.clear, .clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.shownName).font(.largeTitle.bold()).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(.white)
                    SourceLabel(item: item)
                    Label("Aç", systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 130, height: 46)
                        .background(.white, in: .capsule)
                }
                .multilineTextAlignment(.leading)
                .padding(20)
                .padding(.bottom, 12)
            }
    }
}

// MARK: - Dergi

private struct MagazinePage: View {
    private static var red: Color { Color(red: 0.78, green: 0.12, blue: 0.12) }

    @Environment(\.channelHere) private var channelHere
    let title: String
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    /// Filmde ilk sıradaki kapak olur. Canlı'da üstte zaten görüntü var.
    private var cover: MediaItem? { items.first.flatMap { $0.kind == .live ? nil : $0 } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(.largeTitle, design: .serif, weight: .black))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(.black).frame(height: 3).padding(.vertical, 10)
                if let cover { front(cover) }
                ForEach(Numbered.list(items)) { entry in
                    if entry.item.id != cover?.id { row(entry) }
                }
            }
            .padding()
        }
        .refreshable { await refresh() }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(Self.red)
    }

    private func front(_ item: MediaItem) -> some View {
        MediaLink(item: item) {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { Artwork(item: item) }.clipped()
                label("Öne çıkan")
                Text(item.shownName).font(.system(.title, design: .serif, weight: .bold)).lineLimit(3).multilineTextAlignment(.leading)
            }
            .padding(.bottom, 16)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
    }

    private func row(_ entry: Numbered) -> some View {
        let isOpen = entry.item.id == channelHere
        return MediaLink(item: entry.item) {
            VStack(spacing: 0) {
                Rectangle().fill(.black.opacity(0.2)).frame(height: 0.5)
                HStack(spacing: 14) {
                    Text(entry.number + 1, format: .number)
                        .font(.system(.title3, design: .serif))
                        .foregroundStyle(isOpen ? Self.red : .secondary)
                        .frame(minWidth: 34, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        if isOpen { label("Şimdi açık") }
                        Text(entry.item.shownName)
                            .font(.system(.headline, design: .serif))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    TilePicture(item: entry.item).frame(width: 52, height: entry.item.kind == .live ? 44 : 72)
                }
                .padding(.vertical, 10)
            }
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: entry.item))
    }
}

// MARK: - Zaman

/// Kanalların yayını saat çizgisinde. Kırmızı çizgi şu andır.
private struct TimeChannels: View {
    /// Ekrana sığan süre ve bunun geçmişte kalan bölümü, saniye.
    fileprivate static var span: Double { 150 * 60 }
    fileprivate static var past: Double { 30 * 60 }

    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let start = context.date.addingTimeInterval(-Self.past)
            VStack(spacing: 0) {
                hours(from: start)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { TimeRow(item: $0, start: start) }
                    }
                    .padding(.vertical, 8)
                }
                .refreshable { await refresh() }
            }
            .overlay { nowLine }
        }
        .padding(.horizontal, 12)
    }

    /// Yarım saat başları.
    private func hours(from start: Date) -> some View {
        let half = 30.0 * 60
        let first = (start.timeIntervalSinceReferenceDate / half).rounded(.up) * half
        let marks = (0..<5).map { Date(timeIntervalSinceReferenceDate: first + Double($0) * half) }
        return GeometryReader { space in
            ForEach(marks, id: \.self) { mark in
                let x = mark.timeIntervalSince(start) / Self.span * space.size.width
                if x < space.size.width - 36 {
                    Text(mark, format: .dateTime.hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .offset(x: x)
                }
            }
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }

    private var nowLine: some View {
        GeometryReader { space in
            Rectangle().fill(.red).frame(width: 2).offset(x: Self.past / Self.span * space.size.width)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TimeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem
    let start: Date
    @State private var programmes: [Programme] = []

    private var end: Date { start.addingTimeInterval(TimeChannels.span) }

    var body: some View {
        let isOpen = item.id == channelHere
        let shown = programmes.filter { $0.end > start && $0.start < end }
        MediaLink(item: item) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    TilePicture(item: item).frame(width: 30, height: 30)
                    Text(item.shownName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if isOpen { Image(systemName: "play.circle.fill").accessibilityLabel("Şu an açık") }
                }
                bars(shown, isOpen: isOpen)
            }
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .task(id: item.id) {
            let found = await model.programmes(for: item)
            if !Task.isCancelled { programmes = found }
        }
    }

    private func bars(_ shown: [Programme], isOpen: Bool) -> some View {
        GeometryReader { space in
            if shown.isEmpty {
                bar("Yayın akışı yok", width: space.size.width, opacity: isOpen ? 0.2 : 0.06)
            } else {
                ForEach(shown, id: \.self) { programme in
                    let from = max(0, programme.start.timeIntervalSince(start)) / TimeChannels.span * space.size.width
                    let to = min(TimeChannels.span, programme.end.timeIntervalSince(start)) / TimeChannels.span * space.size.width
                    let isNow = programme.start <= .now && programme.end > .now
                    bar(programme.title, width: max(2, to - from - 3), opacity: isNow ? (isOpen ? 0.42 : 0.26) : 0.1).offset(x: from)
                }
            }
        }
        .frame(height: 40)
    }

    private func bar(_ title: String, width: CGFloat, opacity: Double) -> some View {
        Text(title)
            .font(.caption)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 6)
            .frame(width: width, height: 40, alignment: .leading)
            .background(Color(red: 0.4, green: 0.95, blue: 0.7).opacity(opacity), in: .rect(cornerRadius: 9))
            .clipped()
    }
}

/// Film ve diziler eklendikleri güne göre, yeniden eskiye.
private struct TimeFilms: View {
    private struct Day: Identifiable, Sendable {
        /// Tarihi bilinmeyenlerde boştur.
        let date: Date?
        let items: [MediaItem]
        var id: Double { date?.timeIntervalSinceReferenceDate ?? 0 }
    }

    let items: [MediaItem]
    let refresh: @MainActor () async -> Void
    @State private var days: [Day] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(days) { day in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle().fill(.red).frame(width: 12, height: 12).padding(.top, 5)
                            Rectangle().fill(.white.opacity(0.25)).frame(width: 2)
                        }
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(name(of: day)).font(.headline).accessibilityAddTraits(.isHeader)
                            row(day.items)
                        }
                        .padding(.bottom, 22)
                    }
                }
            }
            .padding(.leading)
            .padding(.top, 8)
        }
        .refreshable { await refresh() }
        .task(id: items.count) {
            let items = self.items
            days = await Task.detached { Self.grouped(items) }.value
        }
    }

    private func row(_ items: [MediaItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items) { PosterCell(item: $0).frame(width: 112) }
            }
            .padding(.trailing)
        }
    }

    private func name(of day: Day) -> String {
        guard let date = day.date else { return "Eklenme tarihi bilinmiyor" }
        if Calendar.current.isDateInToday(date) { return "Bugün eklendi" }
        if Calendar.current.isDateInYesterday(date) { return "Dün eklendi" }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR")))
    }

    nonisolated private static func grouped(_ items: [MediaItem]) -> [Day] {
        let calendar = Calendar.current
        let dated = items.filter { ($0.addedAt ?? 0) > 0 }.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        let byDay = Dictionary(grouping: dated) { item in
            calendar.startOfDay(for: Date(timeIntervalSince1970: Double(item.addedAt ?? 0)))
        }
        let days = byDay.keys.sorted(by: >).map { Day(date: $0, items: byDay[$0] ?? []) }
        let others = items.filter { ($0.addedAt ?? 0) <= 0 }
        return others.isEmpty ? days : days + [Day(date: nil, items: others)]
    }
}

// MARK: - Masa

private struct DeskCategories: View {
    let chips: [Chip]
    let selected: String
    let choose: (String) -> Void
    let arrange: () -> Void
    let openMultiScreen: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) { ForEach(chips) { row($0) } }
                }
                .scrollIndicators(.hidden)
                .onAppear { reader.scrollTo(selected, anchor: .center) }
            }
            Divider()
            HStack(spacing: 12) {
                Button("Sırala", systemImage: "arrow.up.arrow.down", action: arrange)
                if let openMultiScreen { Button("Çoklu ekran", systemImage: "rectangle.split.2x2", action: openMultiScreen) }
                CategoryLockButton()
            }
            .labelStyle(.iconOnly)
            .frame(height: 46)
        }
    }

    private func row(_ chip: Chip) -> some View {
        let isChosen = chip.id == selected
        return Button { choose(chip.id) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(chip.title).font(.footnote.weight(isChosen ? .bold : .regular)).lineLimit(2).multilineTextAlignment(.leading)
                if let count = chip.count { Text(count, format: .number).font(.caption2).opacity(0.65) }
            }
            .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 10)
            .background { if isChosen { Rectangle().fill(.tint).opacity(0.14) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(chip.id)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct DeskList: View {
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) { ForEach(items) { DeskRow(item: $0) } }
        }
        .refreshable { await refresh() }
    }
}

private struct DeskRow: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            HStack(spacing: 8) {
                TilePicture(item: item).frame(width: 30, height: item.kind == .live ? 30 : 40).clipShape(.rect(cornerRadius: 4))
                Text(item.shownName).font(.footnote.weight(isOpen ? .bold : .regular)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOpen ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background { if isOpen { Rectangle().fill(.tint) } }
            .overlay(alignment: .bottom) { Divider() }
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

// MARK: - Mozaik

enum MosaicColor {
    static var all: [Color] {
        [
            Color(red: 0.42, green: 0.2, blue: 0.72), Color(red: 0.1, green: 0.5, blue: 0.3), Color(red: 0.78, green: 0.18, blue: 0.2),
            Color(red: 0.36, green: 0.34, blue: 0.84), Color(red: 0.45, green: 0.08, blue: 0.14), Color(red: 0.03, green: 0.45, blue: 0.5),
        ]
    }
}

private struct MosaicPage: View {
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    var body: some View {
        let big = items.first.flatMap { $0.kind == .live ? nil : $0 }
        let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]
        ScrollView {
            LazyVStack(spacing: 10) {
                if let big { front(big) }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Numbered.list(items)) { entry in
                        if entry.item.id != big?.id { MosaicTile(item: entry.item, color: MosaicColor.all[entry.number % MosaicColor.all.count]) }
                    }
                }
            }
            .padding(12)
        }
        .refreshable { await refresh() }
    }

    private func front(_ item: MediaItem) -> some View {
        MediaLink(item: item) {
            Color.clear
                .aspectRatio(1.2, contentMode: .fit)
                .overlay { Artwork(item: item) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    Text(item.shownName).font(.title2.bold()).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(16)
                }
                .cardShape(22)
        }
        .buttonStyle(.card)
        .modifier(RowMenu(item: item))
    }
}

private struct MosaicTile: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem
    let color: Color

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            color
                .frame(height: 128)
                .overlay(alignment: .bottomTrailing) {
                    TilePicture(item: item)
                        .frame(width: item.kind == .live ? 62 : 54, height: item.kind == .live ? 62 : 80)
                        .clipShape(.rect(cornerRadius: 10))
                        .padding(10)
                }
                .overlay(alignment: .topLeading) {
                    Text(item.shownName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(item.kind == .live ? 2 : 4)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .padding(.trailing, item.kind == .live ? 0 : 58)
                }
                .cardShape(20)
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: isOpen ? 4 : 0) }
        }
        .buttonStyle(.card)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

// MARK: - Seçim

struct ScreenDesignPicker: View {
    @AppStorage(ScreenDesign.storageKey) private var design = ScreenDesign.standard

    var body: some View {
        DesignPicker(
            title: "Ekran tasarımı",
            footer: "Canlı TV, Film ve Dizi ekranlarının görünümü. Seçtiğin hemen uygulanır, istediğin zaman Standart'a dönebilirsin.",
            designs: ScreenDesign.allCases, name: { $0.name }, note: { $0.note }, selection: $design
        ) { ScreenSketch(design: $0) }
    }
}

private struct ScreenSketch: View {
    let design: ScreenDesign

    var body: some View {
        switch design {
        case .standard: standard
        case .stage: stage
        case .magazine: magazine
        case .time: time
        case .desk: desk
        case .mosaic: mosaic
        }
    }

    private func lines(_ count: Int, _ color: Color, height: CGFloat = 6) -> some View {
        VStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { _ in Capsule().fill(color).frame(height: height) }
        }
    }

    private var standard: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 8).fill(SketchColor.blue)
            lines(4, .white.opacity(0.2), height: 9)
        }
        .padding(10)
        .background(.black)
    }

    private var stage: some View {
        Rectangle().fill(SketchColor.orange)
            .overlay(alignment: .trailing) {
                lines(7, .white.opacity(0.45)).padding(8).frame(width: 58).frame(maxHeight: .infinity).background(.black.opacity(0.45))
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(.white).frame(width: 52, height: 12)
                    Capsule().fill(.white.opacity(0.6)).frame(width: 34, height: 4)
                }
                .padding(10)
            }
    }

    private var magazine: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Dergi").font(.system(size: 22, weight: .black, design: .serif)).foregroundStyle(.black)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Rectangle().fill(SketchColor.blue)
                    Rectangle().fill(.red).frame(width: 30, height: 7)
                }
                lines(6, .black.opacity(0.3), height: 4).frame(width: 52)
            }
        }
        .padding(10)
        .background(Color(red: 0.97, green: 0.95, blue: 0.91))
    }

    private var time: some View {
        let green = Color(red: 0.4, green: 0.95, blue: 0.7)
        return VStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 6).fill(SketchColor.blue).frame(width: 74, height: 40)
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 4).fill(green.opacity(0.35)).frame(width: 40 + CGFloat(row % 3) * 18)
                    RoundedRectangle(cornerRadius: 4).fill(green.opacity(0.15))
                }
            }
        }
        .padding(10)
        .overlay(alignment: .bottom) { Rectangle().fill(.red).frame(width: 2, height: 76).offset(x: -16) }
        .background(Color(red: 0.03, green: 0.13, blue: 0.11))
    }

    private var desk: some View {
        HStack(alignment: .top, spacing: 7) {
            lines(8, .white.opacity(0.2)).frame(width: 34)
            VStack(spacing: 7) {
                lines(2, .white.opacity(0.3))
                RoundedRectangle(cornerRadius: 3).fill(.blue).frame(height: 11)
                lines(5, .white.opacity(0.3))
            }
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 4).fill(SketchColor.blue).frame(height: 36)
                lines(3, .white.opacity(0.2), height: 4)
            }
            .frame(width: 46)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.1))
    }

    private var mosaic: some View {
        let colors = MosaicColor.all
        return Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            GridRow {
                RoundedRectangle(cornerRadius: 8).fill(SketchColor.blue).gridCellColumns(2)
                RoundedRectangle(cornerRadius: 8).fill(colors[0])
            }
            GridRow { ForEach(1..<4, id: \.self) { RoundedRectangle(cornerRadius: 8).fill(colors[$0]) } }
            GridRow {
                RoundedRectangle(cornerRadius: 8).fill(colors[4])
                RoundedRectangle(cornerRadius: 8).fill(colors[5]).gridCellColumns(2)
            }
        }
        .padding(8)
        .background(.black)
    }
}
