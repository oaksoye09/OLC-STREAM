import StreamCore
import SwiftUI

struct MovieView: View {
    @Environment(AppModel.self) private var model
    /// Birden fazla hesapta varsa izlenecek olan.
    @State private var item: MediaItem
    @State private var details: MovieDetails?
    @State private var loadedID: String?
    @State private var info: TitleInfo?

    init(item: MediaItem) {
        _item = State(initialValue: item)
    }

    var body: some View {
        TitlePage(
            name: item.shownName, info: info,
            facts: [details?.releaseDate, details?.duration, details?.genre].compactMap { $0 },
            plot: details?.plot, cast: details?.cast, director: details?.director
        ) {
            Artwork(item: item)
        } actions: {
            NavigationLink(value: PlayRequest(title: item.shownName, video: .movie(item))) {
                Label(model.progress.resumePoint(item) == nil ? tr("İzle") : tr("Devam et"), systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .mainButton()
            .controlSize(.large)
            if let fraction = model.progress.fraction(item) { ProgressView(value: fraction) }
        } sources: {
            SourcePicker(item: $item)
            MatchButton(item: item) { refreshInfo() }
        } extra: {
            EmptyView()
        }
        .toolbar {
            DownloadButton(item: item)
            WatchedButton(item: item)
            FavoriteButton(item: item)
        }
        // Ayrıntı gelmese de film izlenebilir, bu yüzden hata gösterilmez.
        .onAppear { if details == nil { item = model.preferredVariant(of: item) } }
        .task(id: item.id) {
            guard loadedID != item.id else { return }
            let found = try? await model.movieDetails(item)
            guard !Task.isCancelled else { return }
            loadedID = item.id
            details = found ?? details
            guard info == nil else { return }
            info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID)
            await model.markWatchedOnTrakt(item, info)
        }
    }

    /// Elle seçilen yapımın bilgisi hemen gelir.
    private func refreshInfo() {
        info = nil
        Task { info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID) }
    }
}

struct SeriesView: View {
    @Environment(AppModel.self) private var model
    /// Birden fazla hesapta varsa izlenecek olan.
    @State private var item: MediaItem
    @State private var details: SeriesDetails?
    @State private var info: TitleInfo?
    @State private var failure: String?
    @AppStorage(EpisodeLayout.storageKey) private var layout = EpisodeLayout.vertical
    @State private var seasonNumber: Int?
    @State private var loadedID: String?

    init(item: MediaItem) {
        _item = State(initialValue: item)
    }

    private var season: Season? {
        let number = seasonNumber ?? nextEpisode?.season
        return details?.seasons.first { $0.number == number } ?? details?.seasons.first
    }

    /// Kalınan veya sıradaki bölüm. Dizi hiç izlenmediyse boştur.
    private var nextEpisode: Episode? {
        guard let details, let latest = model.progress.latest(of: item) else { return nil }
        let mark = latest.isFinished ? latest.next : latest.episode
        return details.seasons.flatMap(\.episodes).first { $0.mark == mark }
    }

    var body: some View {
        TitlePage(
            name: item.shownName, info: info, facts: [details?.genre].compactMap { $0 }, plot: details?.plot,
            cast: details?.cast, director: details?.director
        ) {
            Artwork(item: item)
        } actions: {
            if let episode = nextEpisode ?? details?.seasons.first?.episodes.first {
                NavigationLink(value: request(for: episode)) {
                    Label(
                        "\(nextEpisode == nil ? tr("İzle") : tr("Devam et")) · \(episode.mark.text)", systemImage: "play.fill"
                    )
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .mainButton()
                .controlSize(.large)
            }
        } sources: {
            SourcePicker(item: $item)
            MatchButton(item: item) { refreshInfo() }
        } extra: {
            episodes
        }
        .toolbar { FavoriteButton(item: item) }
        .onAppear { if details == nil { item = model.preferredVariant(of: item) } }
        .task(id: item.id) { if loadedID != item.id { await load() } }
    }

    /// Elle seçilen yapımın bilgisi hemen gelir.
    private func refreshInfo() {
        info = nil
        Task { info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID) }
    }

    @ViewBuilder
    private var episodes: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Bölümler")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let details, let season, details.seasons.count > 1 {
                    Picker(tr("Sezon"), selection: Binding(get: { season.number }, set: { seasonNumber = $0 })) {
                        ForEach(details.seasons) { Text("\($0.number). sezon").tag($0.number) }
                    }
                    .toggleStyle(.automatic)
                }
            }
            if let season {
                switch layout {
                case .vertical:
                    LazyVStack(spacing: 0) {
                        ForEach(season.episodes) { episode in
                            link(to: episode)
                            Divider()
                        }
                    }
                case .horizontal:
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(season.episodes) { episode in
                                link(to: episode)
                                    .padding(.horizontal, 14)
                                    .frame(width: 230, height: 104)
                                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                            }
                        }
                    }
                    .frame(height: 104)
                    .scrollClipDisabled()
                }
            } else if let failure {
                Text(failure)
                Button(tr("Yeniden dene")) { Task { await load() } }
            } else if details != nil {
                Text(tr("Bu dizide bölüm yok."))
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal)
    }

    private func link(to episode: Episode) -> some View {
        NavigationLink(value: request(for: episode)) {
            EpisodeRow(series: item, episode: episode)
        }
        .buttonStyle(.plain)
        .contextMenu {
            DownloadButton(item: item, episode: episode)
            WatchedButton(item: item, episode: episode, next: details?.episodes(after: episode).first)
        }
    }

    private func request(for episode: Episode) -> PlayRequest {
        PlayRequest(
            title: episode.title, video: .episode(episode, series: item),
            upcoming: details?.episodes(after: episode) ?? [], earlier: details?.episodes(before: episode) ?? [])
    }

    private func load() async {
        failure = nil
        // Bölümlerin adresleri hesaba özeldir, öncekinin bölümleri kalmamalı.
        details = nil
        do {
            let found = try await model.seriesDetails(item)
            guard !Task.isCancelled else { return }
            details = found
            loadedID = item.id
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.userMessage
        }
        if info == nil {
            info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID)
        }
        if let details { await model.markWatchedOnTrakt(item, info, details) }
    }
}

/// Yapımın bulunduğu hesaplar. Birden fazlaysa hangisinden izleneceği seçilir.
private struct SourcePicker: View {
    @Environment(AppModel.self) private var model
    @Binding var item: MediaItem

    /// Hesap başına bir satır. Aynı yayın birkaç kategoride geçse de bir kez sayılır.
    private var groups: [[MediaItem]] {
        var order: [UUID?] = []
        var copies: [UUID?: [MediaItem]] = [:]
        for variant in model.variants(of: item) {
            if copies[variant.sourceID] == nil { order.append(variant.sourceID) }
            let known = copies[variant.sourceID, default: []]
            if let remoteID = variant.remoteID, let index = known.firstIndex(where: { $0.remoteID == remoteID }) {
                if variant.id == item.id { copies[variant.sourceID]?[index] = variant }
            } else {
                copies[variant.sourceID, default: []].append(variant)
            }
        }
        return order.compactMap { copies[$0] }
    }

    var body: some View {
        let groups = groups
        if groups.count > 1 || groups.first?.count ?? 0 > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Hangi IPTV'den izlensin?")).font(.headline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { offset, copies in
                        row(copies)
                        if offset < groups.count - 1 { Divider().padding(.leading, 16) }
                    }
                }
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
                .clipShape(.rect(cornerRadius: 22))
            }
        } else {
            SourceLabel(item: item)
        }
    }

    private func row(_ copies: [MediaItem]) -> some View {
        let chosen = copies.first { $0.id == item.id }
        let shown = chosen ?? copies[0]
        return HStack(spacing: 0) {
            Button { item = shown } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let source = model.sourceName(of: shown) { Text(source).fontWeight(.medium) }
                        Text(shown.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if chosen != nil { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .contentShape(.rect)
            }
            .buttonStyle(.row)
            .accessibilityAddTraits(chosen != nil ? .isSelected : [])
            if copies.count > 1 {
                // Aynı hesaptaki diğer kopyalar: başka kalite veya dublaj olabilir.
                Menu {
                    Picker(tr("Kopya"), selection: $item) {
                        ForEach(Array(copies.enumerated()), id: \.element.id) { offset, copy in
                            Text("\(offset + 1). \(label(copy))").tag(copy)
                        }
                    }
                } label: {
                    Label(tr("\(copies.count) kopya"), systemImage: "chevron.up.chevron.down")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(.rect)
                }
                .toggleStyle(.automatic)
            }
        }
    }

    private func label(_ copy: MediaItem) -> String {
        let category = model.catalog(of: copy.kind)?.section(id: copy.categoryID)?.category.name
        return [copy.name, category].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct WatchedButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var episode: Episode?
    var next: Episode?

    var body: some View {
        let isWatched = model.progress.isWatched(item, episode: episode?.mark)
        Button(
            isWatched ? tr("İzlenmedi yap") : tr("İzlendi yap"),
            systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
        ) {
            model.updateProgress { $0.setWatched(!isWatched, item, episode: episode?.mark, next: next?.mark) }
            Task {
                let id = await model.info(for: item)?.id
                TraktAccount.shared.mark(TraktTitle(imdbID: id, episode: episode?.mark), isWatched: !isWatched)
            }
        }
    }
}

private struct EpisodeRow: View {
    @Environment(AppModel.self) private var model
    let series: MediaItem
    let episode: Episode

    var body: some View {
        HStack {
            Text(episode.number, format: .number)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(episode.title).multilineTextAlignment(.leading)
                if let duration = episode.duration {
                    Text(duration).font(.caption).foregroundStyle(.secondary)
                }
                if let fraction = model.progress.fraction(series, episode: episode.mark) {
                    ProgressView(value: fraction)
                }
            }
            Spacer(minLength: 0)
            if model.progress.isWatched(series, episode: episode.mark) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel(tr("İzlendi"))
            }
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}
