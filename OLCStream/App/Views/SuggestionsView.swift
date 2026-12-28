import StreamCore
import SwiftUI

/// "Ne izlesem?": hesaplardan izlenmemiş, puanı yüksek beş öneri.
struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    @State private var kind = MediaKind.movie
    @State private var genre: Genre?
    @State private var picks: [Pick] = []
    @State private var isSearching = false
    /// "Başka öner" ile artar.
    @State private var round = 0
    /// Gösterilenler yeniden önerilmez.
    @State private var shown: Set<String> = []

    private struct Pick: Identifiable {
        var id: String { item.id }
        let item: MediaItem
        let info: TitleInfo?
    }

    private struct Question: Hashable {
        let kind: MediaKind
        let genre: Genre?
        let round: Int
        let isLoaded: Bool
    }

    var body: some View {
        let genres = model.catalog(of: kind)?.genres ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Tür", selection: $kind) {
                    Text("Film").tag(MediaKind.movie)
                    Text("Dizi").tag(MediaKind.series)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Hepsi", nil)
                        ForEach(genres) { chip($0.genre.rawValue, $0.genre) }
                    }
                    .padding(.horizontal)
                }
                if isSearching {
                    ProgressView("Senin için bakılıyor…").frame(maxWidth: .infinity, minHeight: 200)
                } else if picks.isEmpty {
                    ContentUnavailableView(
                        "Öneri bulunamadı", systemImage: "film.stack",
                        description: Text("Bir IPTV hesabı ekle veya başka bir tür seç."))
                } else {
                    ForEach(picks) { row($0) }
                    Button("Başka öner", systemImage: "shuffle") { round += 1 }
                        .mainButton()
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Ne izlesem?")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: kind) { await model.loadIfNeeded(kind) }
        .task(id: Question(kind: kind, genre: genre, round: round, isLoaded: model.catalog(of: kind) != nil)) { await search() }
        .onChange(of: kind) { genre = nil }
    }

    private func chip(_ name: String, _ value: Genre?) -> some View {
        Button(name) { genre = value }
            .glassButton(isLit: genre == value)
            .accessibilityAddTraits(genre == value ? .isSelected : [])
    }

    private func row(_ pick: Pick) -> some View {
        NavigationLink(value: pick.item) {
            HStack(alignment: .top, spacing: 14) {
                Color.clear
                    .frame(width: 84, height: 126)
                    .overlay { Artwork(item: pick.item) }
                    .cardShape()
                VStack(alignment: .leading, spacing: 6) {
                    Text(pick.info?.name ?? pick.item.name).font(.headline).lineLimit(2)
                    HStack(spacing: 8) {
                        RatingLabel(info: pick.info)
                        if let year = pick.info?.year { Text(String(year)).font(.caption).foregroundStyle(.secondary) }
                    }
                    if let plot = pick.info?.plot { Text(plot).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
                    SourceLabel(item: pick.item)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal)
            .contentShape(.rect)
        }
        .buttonStyle(.card)
    }

    private func search() async {
        guard let catalog = model.catalog(of: kind) else {
            picks = []
            return
        }
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        let all = genre.flatMap { genre in catalog.genres.first { $0.genre == genre }?.items } ?? catalog.sections.flatMap(\.items)
        let watched = Set(model.watched.map(\.id)).union(model.continueWatching.map(\.item.id))
        let fresh = all.filter { !watched.contains($0.id) && !shown.contains($0.id) }
        // Puan tek tek sorulduğu için rastgele yirmi başlığın en iyileri seçilir.
        let candidates = catalog.oncePerTitle(Array(fresh.shuffled().prefix(20)))
        var found: [Pick] = []
        for start in stride(from: 0, to: candidates.count, by: 5) {
            let tasks = candidates[start..<min(start + 5, candidates.count)].map { item in
                Task { Pick(item: item, info: await model.info(for: item)) }
            }
            for task in tasks { found.append(await task.value) }
            guard !Task.isCancelled else { return }
        }
        picks = Array(found.sorted { ($0.info?.rating ?? 0) > ($1.info?.rating ?? 0) }.prefix(5))
        shown.formUnion(picks.map(\.id))
    }
}
