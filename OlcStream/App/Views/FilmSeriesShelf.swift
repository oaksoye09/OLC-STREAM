import StreamCore
import SwiftUI

/// Film sayfasında aynı serinin filmleri, Dizi sayfasında aynı evrenin dizileri. Bütün adlar okunduğu için arka planda hazırlanır.
struct FilmSeriesShelf: View {
    private static let limit = 20

    let kind: MediaKind
    let catalog: Catalog
    @State private var series: [FilmSeries] = []

    /// Liste yenilenince seriler yeniden aranır.
    private struct Version: Equatable {
        let sections: Int
        let newest: String?
    }

    var body: some View {
        VStack(spacing: 0) {
            if !series.isEmpty {
                Shelf(title: kind.seriesTitle) {
                    NavigationLink("Tümü", value: FilmSeriesList(title: kind.seriesTitle, series: series))
                } content: {
                    ForEach(series.prefix(Self.limit)) { SeriesCard(series: $0).posterWidth() }
                }
            }
        }
        .task(id: Version(sections: catalog.sections.count, newest: catalog.newest.first?.id)) {
            let catalog = catalog
            series = await Task.detached(priority: .userInitiated) {
                FilmSeries.all(in: catalog.oncePerTitle(catalog.sections.flatMap(\.items)))
            }.value
        }
    }
}

extension MediaKind {
    fileprivate var seriesTitle: String { self == .series ? "Dizi serileri" : "Film serileri" }
}

struct FilmSeriesList: Hashable {
    let title: String
    let series: [FilmSeries]
}

/// Bütün seriler. Bir seriye dokununca filmleri sırasıyla açılır.
struct FilmSeriesPage: View {
    let list: FilmSeriesList

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                ForEach(list.series) { SeriesCard(series: $0) }
            }
            .padding()
        }
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// İlk filmin afişi, arkasında üst üste duran öteki filmler.
private struct SeriesCard: View {
    let series: FilmSeries

    var body: some View {
        NavigationLink(value: series) {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { if let first = series.films.first { Artwork(item: first) } }
                    .cardShape()
                    .background {
                        RoundedRectangle(cornerRadius: 16).fill(.secondary.opacity(0.35)).padding(.horizontal, 8).offset(y: -6)
                    }
                    .padding(.top, 6)
                Text(series.title)
                    .font(.caption)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text("\(series.films.count) \(series.films.first?.kind == .series ? "dizi" : "film")").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.card)
    }
}
