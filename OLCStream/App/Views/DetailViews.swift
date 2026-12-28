import StreamCore
import SwiftUI

struct MovieView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var details: MovieDetails?
    @State private var info: TitleInfo?

    var body: some View {
        TitlePage(
            name: item.name, info: info,
            facts: [details?.releaseDate, details?.duration, details?.genre].compactMap { $0 },
            plot: details?.plot, cast: details?.cast
        ) {
            Artwork(item: item)
        } actions: {
            NavigationLink(value: PlayRequest(title: item.name, video: .movie(item))) {
                Label(model.progress.resumePoint(item) == nil ? "İzle" : "Devam et", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if let fraction = model.progress.fraction(item) { ProgressView(value: fraction) }
            SourceLabel(item: item)
        } extra: {
            EmptyView()
        }
        .toolbar {
            WatchedButton(item: item)
            FavoriteButton(item: item)
        }
        // Ayrıntı gelmese de film izlenebilir, bu yüzden hata gösterilmez.
        .task {
            guard details == nil else { return }
            details = try? await model.movieDetails(item)
            info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID)
        }
    }
}

struct SeriesView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var details: SeriesDetails?
    @State private var info: TitleInfo?
    @State private var failure: String?
    @State private var seasonNumber: Int?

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
            name: item.name, info: info, facts: [details?.genre].compactMap { $0 }, plot: details?.plot
        ) {
            Artwork(item: item)
        } actions: {
            if let episode = nextEpisode ?? details?.seasons.first?.episodes.first {
                NavigationLink(value: request(for: episode)) {
                    Label(
                        "\(nextEpisode == nil ? "İzle" : "Devam et") · \(episode.mark.text)", systemImage: "play.fill"
                    )
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            SourceLabel(item: item)
        } extra: {
            episodes
        }
        .toolbar { FavoriteButton(item: item) }
        .task { if details == nil { await load() } }
    }

    @ViewBuilder
    private var episodes: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Bölümler").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let details, let season, details.seasons.count > 1 {
                    Picker("Sezon", selection: Binding(get: { season.number }, set: { seasonNumber = $0 })) {
                        ForEach(details.seasons) { Text("\($0.number). sezon").tag($0.number) }
                    }
                }
            }
            if let season {
                LazyVStack(spacing: 0) {
                    ForEach(season.episodes) { episode in
                        NavigationLink(value: request(for: episode)) {
                            EpisodeRow(series: item, episode: episode)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            WatchedButton(item: item, episode: episode, next: details?.episodes(after: episode).first)
                        }
                        Divider()
                    }
                }
            } else if let failure {
                Text(failure)
                Button("Yeniden dene") { Task { await load() } }
            } else if details != nil {
                Text("Bu dizide bölüm yok.")
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal)
    }

    private func request(for episode: Episode) -> PlayRequest {
        PlayRequest(
            title: episode.title, video: .episode(episode, series: item),
            upcoming: details?.episodes(after: episode) ?? [])
    }

    private func load() async {
        failure = nil
        do {
            details = try await model.seriesDetails(item)
        } catch {
            failure = error.userMessage
        }
        info = await model.info(for: item, originalName: details?.originalName, tmdbID: details?.tmdbID)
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
            isWatched ? "İzlenmedi yap" : "İzlendi yap",
            systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
        ) {
            model.updateProgress { $0.setWatched(!isWatched, item, episode: episode?.mark, next: next?.mark) }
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
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("İzlendi")
            }
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}
