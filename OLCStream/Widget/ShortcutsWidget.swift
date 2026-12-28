import SwiftUI
import WidgetKit

/// Uygulamanın bölümlerini açan düğmeler. Simge menüsündeki dört satır sınırı burada yoktur.
struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "kisayollar", provider: ShortcutsProvider()) { _ in
            ShortcutsView().containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Kısayollar")
        .description("Canlı TV, filmler, diziler ve radyo tek dokunuşta.")
        .supportedFamilies([.systemMedium])
    }
}

private struct ShortcutsEntry: TimelineEntry {
    let date: Date
}

private struct ShortcutsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShortcutsEntry {
        ShortcutsEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (ShortcutsEntry) -> Void) {
        completion(ShortcutsEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<ShortcutsEntry>) -> Void) {
        completion(Timeline(entries: [ShortcutsEntry(date: .now)], policy: .never))
    }
}

private struct ShortcutsView: View {
    /// Adresler uygulamadaki `HomeScreenAction` değerleridir.
    private static let rows = [
        [("devamEt", "Devam et", "play.circle"), ("yeniEklenenler", "Yeni", "sparkles"), ("canli", "Canlı TV", "tv")],
        [("filmler", "Filmler", "film"), ("diziler", "Diziler", "rectangle.stack"), ("radyo", "Radyo", "radio")],
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Self.rows, id: \.first?.0) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.0) { action, name, symbol in
                        if let url = URL(string: "olcstream://sayfa/\(action)") {
                            Link(destination: url) {
                                VStack(spacing: 4) {
                                    Image(systemName: symbol).font(.title3)
                                    Text(name).font(.caption2.weight(.medium)).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                            }
                        }
                    }
                }
            }
        }
    }
}
