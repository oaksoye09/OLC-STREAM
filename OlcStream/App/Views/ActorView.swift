import StreamCore
import SwiftUI

struct Performer: Hashable {
    let name: String
}

/// Film sayfasındaki oyuncular. Dokununca oyuncunun diğer yapımları açılır.
struct CastRow: View {
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Oyuncular")).font(.headline).accessibilityAddTraits(.isHeader).padding(.horizontal)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(names, id: \.self) { name in
                        NavigationLink(value: Performer(name: name)) {
                            VStack(spacing: 6) {
                                ActorPhoto(name: name).frame(width: 76, height: 76)
                                Text(name).font(.caption).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .frame(width: 84)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
        .task(id: names) { await ActorPortraits.shared.load(names) }
    }
}

struct ActorPhoto: View {
    let name: String

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay {
                AsyncImage(url: ActorPortraits.shared.photos[name]) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.fill").font(.title2).foregroundStyle(.secondary)
                    }
                }
            }
            // Portrelerde yüz üst yarıdadır.
            .clipShape(.circle)
            .accessibilityHidden(true)
    }
}

/// Oyuncunun film ve dizileri. Hesaplarda bulunanlar başta durur ve oradan açılır.
struct ActorView: View {
    @Environment(AppModel.self) private var model
    let actor: Performer
    @State private var owned: [MediaItem] = []
    @State private var others: [TitleInfo] = []
    /// Hesaplardaki yapımlar aranırken doğrudur.
    @State private var isLoading = true
    @State private var isDone = false
    @State private var isFromTMDB = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 10) {
                    ActorPhoto(name: actor.name).frame(width: 130, height: 130)
                    Text(actor.name).font(.title.bold()).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                if !owned.isEmpty {
                    section(tr("Hesaplarında")) { ForEach(owned) { PosterCell(item: $0) } }
                }
                if !others.isEmpty {
                    section(owned.isEmpty ? tr("Film ve dizileri") : tr("Diğer film ve dizileri")) {
                        ForEach(others) { TitleCard(title: $0) }
                    }
                }
                if isLoading {
                    ProgressView(tr("Film ve dizileri aranıyor")).frame(maxWidth: .infinity)
                } else if owned.isEmpty, others.isEmpty {
                    Text(tr("Bu oyuncunun başka film veya dizisi bulunamadı."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                Text(isFromTMDB ? tr("Kaynak: TMDB, Vikipedi, Wikimedia Commons") : tr("Kaynak: Vikiveri, Vikipedi, Wikimedia Commons"))
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal)
            }
            .padding(.vertical)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await ActorPortraits.shared.load([actor.name]) }
        .task { if !isDone { await load() } }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                content()
            }
        }
        .padding(.horizontal)
    }

    private func load() async {
        let works = ActorWorks(http: URLSessionFetcher())
        let name = actor.name
        let titles = model.titles
        async let listed = try? titles.works(of: name)
        async let popular = try? works.popular(name)
        async let all = try? works.all(name)
        await model.loadIfNeeded(.movie)
        await model.loadIfNeeded(.series)
        let films = model.catalog(of: .movie)
        let series = model.catalog(of: .series)
        // On binlerce ad ayıklanır, ekran bu sırada donmaz.
        let indexes = await Task.detached {
            var indexes: [MediaKind: TitleIndex] = [:]
            if let films { indexes[.movie] = TitleIndex(films) }
            if let series { indexes[.series] = TitleIndex(series) }
            return indexes
        }.value

        // TMDB'nin listesi hem tam hem Türkçedir, varsa ötekiler beklenmez.
        let known = await listed ?? []
        guard !Task.isCancelled else { return }
        if !known.isEmpty {
            show(known, indexes)
            isFromTMDB = true
            isLoading = false
            isDone = true
            return
        }

        // Tam liste gecikebilir, o gelene kadar bilinenler görünür.
        let first = await popular ?? []
        guard !Task.isCancelled else { return }
        show(first, indexes)
        let full = await all ?? []
        guard !Task.isCancelled else { return }
        // Vikiveri'de az yapımı yazılan oyuncularda iki liste birleşir.
        let ids = Set(full.map(\.id))
        if !full.isEmpty { show(full + (full.count < 10 ? first.filter { !ids.contains($0.id) } : []), indexes) }
        isLoading = false
        isDone = true
    }

    private func show(_ titles: [TitleInfo], _ indexes: [MediaKind: TitleIndex]) {
        let found = [MediaKind.movie, .series].flatMap { kind in
            indexes[kind]?.items(for: titles.filter { $0.kind == kind }) ?? []
        }
        let foundIDs = Set(found.map(\.title.id))
        owned = found.map(\.item)
        others = titles.filter { !foundIDs.contains($0.id) }
    }
}
