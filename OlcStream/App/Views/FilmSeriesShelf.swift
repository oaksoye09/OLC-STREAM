import StreamCore
import SwiftUI

/// Film sayfasında aynı serinin filmleri, Dizi sayfasında aynı evrenin dizileri.
struct FilmSeriesShelf: View {
    private static let limit = 20

    @Environment(AppModel.self) private var model
    let kind: MediaKind

    var body: some View {
        let series = model.series(of: kind)
        if !series.isEmpty {
            Shelf(title: kind.seriesTitle) {
                NavigationLink(tr("Tümü"), value: FilmSeriesList(title: kind.seriesTitle, series: series))
            } content: {
                ForEach(series.prefix(Self.limit)) { SeriesCard(series: $0).posterWidth() }
            }
        }
    }
}

extension MediaKind {
    fileprivate var seriesTitle: String { self == .series ? tr("Dizi serileri") : tr("Film serileri") }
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
                Text("\(series.films.count) \(series.films.first?.kind == .series ? tr("dizi") : tr("film"))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.card)
    }
}
