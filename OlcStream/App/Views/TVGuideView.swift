import StreamCore
import SwiftUI

/// "TV rehberi": bir kategorinin kanalları ve yanlarında şimdiki ile sıradaki programlar.
struct TVGuideView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    /// Boşsa favoriler.
    @State private var chosen: String?

    var body: some View {
        let sections = model.catalog(of: .live)?.sections ?? []
        let favorites = model.favorites.filter { $0.kind == .live }
        let current = chosen ?? (favorites.isEmpty ? first(of: sections) : "")
        let channels = current.isEmpty ? favorites : sections.first { $0.id == current }?.items ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(channels) { GuideRow(channel: $0) }
            }
            .padding(.vertical)
        }
        .overlay {
            if model.catalog(of: .live) == nil, model.isLoading(.live) {
                ProgressView(tr("Yükleniyor"))
            } else if channels.isEmpty {
                ContentUnavailableView(
                    tr("Kanal yok"), systemImage: "tv", description: Text(tr("IPTV hesabını ekle veya başka bir kategori seç.")))
            }
        }
        .navigationTitle(tr("TV rehberi"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu(tr("Kategori"), systemImage: "line.3.horizontal.decrease.circle") {
                Picker(tr("Kategori"), selection: Binding(get: { current }, set: { chosen = $0 })) {
                    if !favorites.isEmpty { Text(tr("Favoriler")).tag("") }
                    ForEach(sections) { Text($0.category.shownName).tag($0.id) }
                }
            }
            .toggleStyle(.automatic)
        }
        .task { await model.loadIfNeeded(.live) }
    }

    /// Canlı'da en son bakılan kategori, yoksa ilki.
    private func first(of sections: [Catalog.Section]) -> String {
        (sections.first { $0.id == lastCategory } ?? sections.first)?.id ?? ""
    }
}

private struct GuideRow: View {
    @Environment(AppModel.self) private var model
    let channel: MediaItem
    /// Yanıt gelene kadar `nil`.
    @State private var programmes: [Programme]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: channel) {
                HStack(spacing: 10) {
                    Artwork(item: channel)
                        .frame(width: 40, height: 40)
                        .background(Color(.secondarySystemBackground))
                        .cardShape(10)
                    Text(channel.shownName).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
            TimelineView(.everyMinute) { context in
                shows(at: context.date)
            }
        }
        // Yalnızca ekrana gelen kanallar sorulur, sunucu yorulmaz.
        .task(id: channel.id) {
            let found = await model.programmes(for: channel)
            if !Task.isCancelled { programmes = found.sorted { $0.start < $1.start } }
        }
    }

    @ViewBuilder
    private func shows(at now: Date) -> some View {
        let left = (programmes ?? []).filter { $0.end > now }
        if left.isEmpty {
            Text(programmes == nil ? tr("Yükleniyor") : tr("Yayın akışı yok"))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .frame(minHeight: 64)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(left, id: \.self) { ProgrammeCard(programme: $0, now: now) }
                }
                .padding(.horizontal)
            }
        }
    }
}

private struct ProgrammeCard: View {
    let programme: Programme
    let now: Date

    var body: some View {
        let isOn = programme.start <= now
        VStack(alignment: .leading, spacing: 4) {
            Text(hours).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Text(programme.title).font(.subheadline).fontWeight(isOn ? .semibold : .regular).lineLimit(1)
            if isOn {
                ProgressView(value: share).accessibilityHidden(true)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .frame(width: 190, height: 72, alignment: .topLeading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(isOn ? tr("Şimdi") : hours), \(programme.title)")
    }

    private var hours: String {
        let style = Date.FormatStyle.dateTime.hour().minute()
        return "\(programme.start.formatted(style)) - \(programme.end.formatted(style))"
    }

    private var share: Double {
        let length = programme.end.timeIntervalSince(programme.start)
        guard length > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(programme.start) / length))
    }
}
