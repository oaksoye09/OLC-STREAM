import StreamCore
import SwiftUI

// Ana sayfanın kapalı gelen satırları. Ayarlar > Ana sayfa'dan açılır.

/// Sade ana sayfanın bölüm düğmeleri.
struct HomeShortcuts: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            box(.live, 0x0A6FC2) { AppLinks.shared.requestedTab = .live }
            box(.movie, 0xC0762B) { AppLinks.shared.requestedTab = .movie }
            box(.series, 0x8E2FB0) { AppLinks.shared.requestedTab = .series }
            box(.sports, 0x2E9B45) { AppLinks.shared.requestsSports = true }
            box(.radio, 0xB8324F) { AppLinks.shared.requestsRadio = true }
            box(.discover, 0x10909B) { AppLinks.shared.requestsDiscover = true }
        }
        .padding(.horizontal)
    }

    private func box(_ tab: MainTab, _ color: UInt32, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: tab.symbol).font(.title)
                Text(tab.title).font(.headline).lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 100)
            .background(Color(uiColor: UIColor(rgb: color)).gradient)
            .cardShape(20)
        }
        .buttonStyle(.card)
    }
}

struct RecentChannelShelf: View {
    @Environment(AppModel.self) private var model
    let channels: [MediaItem]

    var body: some View {
        if !channels.isEmpty {
            Shelf(title: tr("Son izlenen kanallar")) {
                ForEach(channels) { channel in
                    ChannelCard(item: channel)
                        .overlay(alignment: .topTrailing) {
                            Button { withAnimation { model.removeRecent(channel) } } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.55))
                                    .frame(width: 36, height: 36)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tr("\(channel.shownName), son izlenenlerden sil"))
                        }
                }
            }
        }
    }
}

/// Çok izlenenlerden hesapta bulunanlar.
struct PopularHere: View {
    @Environment(AppModel.self) private var model
    let shelves: [TitleShelf]
    let refreshes: Int
    @State private var items: [MediaItem] = []

    private struct Request: Equatable {
        let refreshes: Int
        let refresh: Date?
        let hasLists: Bool
    }

    var body: some View {
        Group {
            if items.isEmpty {
                // `task` bağlanacak bir görünüm ister.
                Color.clear.frame(height: 0)
            } else {
                Shelf(title: tr("Popüler")) {
                    NavigationLink(tr("Tümünü gör"), value: HomeView.Page.popular(items))
                } content: {
                    ForEach(items.prefix(20)) { PosterCell(item: $0).posterWidth() }
                }
            }
        }
        .task(id: Request(refreshes: refreshes, refresh: model.lastRefresh, hasLists: model.catalog(of: .movie) != nil)) { await load() }
    }

    private func load() async {
        if let found = await Self.find(shelves, model) { items = found }
    }

    /// Yarıda kesilirse boş döner.
    static func find(_ shelves: [TitleShelf], _ model: AppModel) async -> [MediaItem]? {
        var found: [[MediaItem]] = []
        for shelf in shelves {
            guard let catalog = model.catalog(of: shelf.kind), let titles = try? await model.titles.titles(of: shelf) else { continue }
            found.append(await owned(titles, catalog))
        }
        guard !Task.isCancelled else { return nil }
        // Filmler ve diziler sırayla karışır.
        let longest = found.map(\.count).max() ?? 0
        return (0..<longest).flatMap { index in found.compactMap { $0.indices.contains(index) ? $0[index] : nil } }
    }

    @concurrent
    private nonisolated static func owned(_ titles: [TitleInfo], _ catalog: Catalog) async -> [MediaItem] {
        TitleIndex(catalog).items(for: titles).map(\.item)
    }
}

struct SmartListShelves: View {
    @State private var names = Names.shared

    var body: some View {
        ForEach(names.lists) { SmartListShelf(list: $0) }
    }
}

private struct SmartListShelf: View {
    @Environment(AppModel.self) private var model
    let list: SmartList
    @State private var items: [MediaItem] = []

    private struct Request: Equatable {
        let list: SmartList
        let refresh: Date?
        let hasList: Bool
    }

    var body: some View {
        Group {
            if items.isEmpty {
                Color.clear.frame(height: 0)
            } else {
                Shelf(title: list.name) {
                    NavigationLink(tr("Tümü"), value: list)
                } content: {
                    ForEach(items) { PosterCell(item: $0).posterWidth() }
                }
            }
        }
        .task(id: Request(list: list, refresh: model.lastRefresh, hasList: model.catalog(of: list.kind) != nil)) {
            guard let catalog = model.catalog(of: list.kind) else { return }
            let found = await SmartListPage.items(list, catalog)
            if !Task.isCancelled { items = Array(found.prefix(12)) }
        }
    }
}

struct WishShelf: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        if !notifier.wishes.isEmpty {
            Shelf(title: tr("Beklediklerin")) { ForEach(notifier.wishes) { TitleCard(title: $0).posterWidth() } }
        }
    }
}

struct ReminderShelf: View {
    @Environment(Notifier.self) private var notifier
    @State private var reminders: [Notifier.UpcomingReminder] = []

    var body: some View {
        Group {
            if reminders.isEmpty {
                Color.clear.frame(height: 0)
            } else {
                Shelf(title: tr("Hatırlatıcılar")) { ForEach(reminders) { card($0) } }
            }
        }
        .task(id: notifier.reminders) { reminders = await notifier.upcomingReminders() }
    }

    private func card(_ reminder: Notifier.UpcomingReminder) -> some View {
        MediaLink(item: reminder.channel) {
            VStack(alignment: .leading, spacing: 4) {
                Label(reminder.start.formatted(.dateTime.weekday().hour().minute()), systemImage: "bell.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(reminder.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(reminder.channel.shownName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .foregroundStyle(Color.primary)
            .padding(14)
            .frame(width: 210, height: 118, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cardShape(20)
        }
        .buttonStyle(.card)
        .contextMenu {
            Button(tr("Hatırlatmayı kaldır"), systemImage: "bell.slash", role: .destructive) { notifier.removeReminder(reminder.id) }
        }
    }
}

struct RadioShelf: View {
    @Environment(RadioPlayer.self) private var radio
    let title: String
    let isFavorites: Bool

    var body: some View {
        let stations = isFavorites ? radio.favorites : radio.recents
        if !stations.isEmpty {
            Shelf(title: title) { ForEach(stations.prefix(20)) { card($0, in: stations) } }
        }
    }

    private func card(_ station: RadioStation, in stations: [RadioStation]) -> some View {
        let isPlaying = radio.station?.id == station.id
        return Button {
            radio.play(station, in: stations)
            AppLinks.shared.requestsRadio = true
        } label: {
            VStack(spacing: 6) {
                StationLogo(station: station)
                    .scaleEffect(1.5)
                    .frame(width: 92, height: 92)
                    .background(Color(.secondarySystemBackground))
                    .cardShape(22)
                    .overlay(alignment: .bottomTrailing) {
                        if isPlaying { Image(systemName: "waveform").foregroundStyle(.tint).padding(8).accessibilityLabel(tr("Çalıyor")) }
                    }
                Text(station.name).font(.caption).foregroundStyle(Color.primary).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(width: 92)
        }
        .buttonStyle(.card)
    }
}

/// Hesapların bitiş günü ve izleyen cihaz sayısı. Sunucu adresi yazmaz.
struct AccountShelf: View {
    @Environment(AppModel.self) private var model
    @AppStorage(HomeRow.accountLimitKey) private var smallLimit = 0
    @AppStorage(HomeRow.detailLimitKey) private var largeLimit = 0
    let refreshes: Int
    var isLarge = false
    let open: @MainActor () -> Void

    var body: some View {
        let all = model.sources.filter { $0.kind == .xtream }
        let limit = isLarge ? largeLimit : smallLimit
        let shown = limit > 0 ? Array(all.prefix(limit)) : all
        if !shown.isEmpty {
            Shelf(title: isLarge ? tr("Hesap bilgileri") : tr("Hesap durumu")) {
                ForEach(shown) { source in
                    Button(action: open) { AccountCard(source: source, refreshes: refreshes, isLarge: isLarge) }.buttonStyle(.card)
                }
            }
        }
    }
}

private struct AccountCard: View {
    @Environment(AppModel.self) private var model
    let source: Source
    let refreshes: Int
    let isLarge: Bool
    @State private var report: AppModel.AccountReport?
    @State private var hasFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(hasFailed ? Color.red : report == nil ? Color.gray : Color.green).frame(width: 9, height: 9)
                Text(source.name).font(.headline).lineLimit(1)
            }
            Spacer(minLength: 0)
            if hasFailed {
                Text(tr("Yanıt vermiyor")).font(.subheadline).foregroundStyle(.red)
            } else if let report {
                details(report.status)
            } else {
                Text(tr("Bakılıyor")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(Color.primary)
        .padding(14)
        .frame(width: isLarge ? 320 : 210, height: isLarge ? 180 : 130, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cardShape(20)
        .task(id: refreshes) {
            do {
                report = try await model.accountReport(of: source)
                hasFailed = false
            } catch {
                if !Task.isCancelled { hasFailed = true }
            }
        }
    }

    @ViewBuilder
    private func details(_ status: AccountStatus) -> some View {
        if let expiry = status.expiry {
            let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 0
            Text(expiry < .now ? tr("Süresi doldu") : tr("\(days) gün kaldı"))
                .font(isLarge ? .largeTitle.bold() : .title3.bold())
                .foregroundStyle(days < 7 ? Color.orange : Color.primary)
            Text(tr("Bitiş \(expiry.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: AppLanguage.locale)))")).font(isLarge ? .subheadline : .caption).foregroundStyle(.secondary)
        } else {
            Text(tr("Süresiz")).font(isLarge ? .largeTitle.bold() : .title3.bold())
        }
        if let most = status.maxConnections {
            Text(tr("İzleyen cihaz \(status.activeConnections ?? 0) / \(most)")).font(isLarge ? .subheadline : .caption).foregroundStyle(.secondary)
            if isLarge, most > 0 { ProgressView(value: min(Double(status.activeConnections ?? 0) / Double(most), 1)) }
        }
    }
}

/// Ana sayfadaki maç satırları, kapalı gelir. Maç yoksa hiçbir şey görünmez.
struct MatchShelf: View {
    enum Kind { case favoriteTeams, today, popular }

    let kind: Kind
    private let sports = SportsModel.shared

    var body: some View {
        switch kind {
        case .favoriteTeams:
            let matches = sports.homeFavorites
            shelf(tr("Favori takımım"), matches.next, isFeatured: true)
            shelf(tr("Son sonuçlar"), matches.results, isFeatured: false)
        case .today: shelf(tr("Bugün canlıda"), Array(sports.homeToday.prefix(20)), isFeatured: false)
        case .popular: shelf(tr("Günün popüler maçları"), sports.homePopular, isFeatured: true)
        }
    }

    @ViewBuilder private func shelf(_ title: String, _ matches: [SportsMatch], isFeatured: Bool) -> some View {
        if !matches.isEmpty {
            Shelf(title: title) { ForEach(matches) { MatchTile(match: $0, isFeatured: isFeatured) } }
        }
    }
}
