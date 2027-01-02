import StreamCore
import SwiftUI
import WidgetKit

/// Uygulamanın bölümlerini açan düğmeler. Simge menüsündeki dört satır sınırı burada yoktur.
struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "kisayollar", provider: ShortcutsProvider()) { _ in
            ShortcutsView().containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName(tr("Kısayollar"))
        .description(tr("Canlı TV, filmler, diziler ve radyo tek dokunuşta."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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
    @Environment(\.widgetFamily) private var family
    /// Adresler uygulamadaki `HomeScreenAction` değerleridir.
    private static let rows = [
        [("devamEt", tr("Devam et"), "play.circle"), ("yeniEklenenler", tr("Yeni"), "sparkles"), ("canli", tr("Canlı TV"), "tv")],
        [("filmler", tr("Filmler"), "film"), ("diziler", tr("Diziler"), "rectangle.stack"), ("radyo", tr("Radyo"), "radio")],
    ]

    var body: some View {
        // Küçük widget'ta iPhone tek dokunma alanına izin verir.
        if family == .systemSmall {
            VStack(spacing: 8) {
                Image(systemName: "tv").font(.largeTitle).foregroundStyle(.tint)
                Text(tr("Canlı TV")).font(.headline)
            }
            .widgetURL(URL(string: "olcstream://sayfa/canli"))
        } else {
            grid
        }
    }

    private var grid: some View {
        VStack(spacing: 8) {
            ForEach(Self.rows, id: \.first?.0) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.0) { action, name, symbol in
                        if let url = URL(string: "olcstream://sayfa/\(action)") {
                            Link(destination: url) {
                                VStack(spacing: 4) {
                                    Image(systemName: symbol).font(family == .systemLarge ? .largeTitle : .title3)
                                    Text(name).font(family == .systemLarge ? .headline : .caption2.weight(.medium)).lineLimit(1)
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
