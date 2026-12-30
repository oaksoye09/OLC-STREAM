import StreamCore
import SwiftUI

/// Açık kanalın bilgileri: adı, hesabı, kategorisi, yayının ölçüleri, şimdiki ve sıradaki program.
struct ChannelInfo: View {
    let channel: MediaItem
    /// Kategorisindeki sırası.
    let number: Int?
    /// Yayının geldiği hesap, birden fazla hesap varsa. Her görünümde yazılır.
    let source: String?
    let details: [String]
    let programmes: [Programme]
    /// Yayının ölçüleri oynarken değişir, bu yüzden her seferinde yeniden sorulur.
    let facts: @MainActor () -> StreamFacts
    /// Görüntü iyileştirme açıksa neyi değiştirdiği.
    var enhancement: String?
    /// Dikeyde görüntü küçüktür: sıradaki program ve kutu zemini yazılmaz.
    var isCompact = false
    @AppStorage(LiveSettings.infoStyle) private var style = InfoBarStyle.flow
    @AppStorage(LiveSettings.guideColor) private var color = GuideColor.app

    var body: some View {
        let isBoxed = !isCompact && (style == .corner || style == .panel)
        content
            .padding(isBoxed ? 14 : 0)
            .background { if isBoxed { RoundedRectangle(cornerRadius: 22).fill(.black.opacity(0.55)) } }
            .frame(maxWidth: isCompact ? .infinity : style.width)
    }

    private var content: some View {
        TimelineView(.periodic(from: .now, by: 3)) { timeline in
            HStack(spacing: 14) {
                if style != .simple {
                    Artwork(item: channel)
                        .frame(width: isCompact ? 44 : style.pictureSize, height: isCompact ? 44 : style.pictureSize)
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                    HStack(spacing: 8) {
                        if let number { Text("\(number)").monospacedDigit().foregroundStyle(.secondary) }
                        Text(channel.name)
                    }
                    .font(.headline)
                    .lineLimit(1)
                    let lines = [source].compactMap { $0 } + (style == .flow || style == .panel ? details : [])
                    if !lines.isEmpty {
                        Text(lines.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if style == .flow || style == .panel { measures }
                    guide(at: timeline.date)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var measures: some View {
        let labels = facts().labels
        if !labels.isEmpty {
            HStack(spacing: 5) {
                if let enhancement {
                    Label(enhancement, systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .foregroundStyle(.black)
                        .background(.white.opacity(0.9), in: .rect(cornerRadius: 5))
                }
                ForEach(labels, id: \.self) { label in
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.fill.secondary, in: .rect(cornerRadius: 5))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func guide(at now: Date) -> some View {
        if let current = programmes.first(where: { $0.start <= now && now < $0.end }) {
            HStack(spacing: 8) {
                Text(current.title).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                Text(hours(of: current)).foregroundStyle(.secondary).fixedSize()
                Text("\(max(Int(current.end.timeIntervalSince(now) / 60), 1)) dk")
                    .fontWeight(.semibold)
                    .fixedSize()
                    .accessibilityLabel("\(max(Int(current.end.timeIntervalSince(now) / 60), 1)) dakika kaldı")
            }
            .font(.subheadline)
            ProgressView(value: now.timeIntervalSince(current.start), total: current.end.timeIntervalSince(current.start))
                .tint(color.color)
                .accessibilityHidden(true)
        }
        if style != .simple, !isCompact, let next = programmes.filter({ $0.start > now }).min(by: { $0.start < $1.start }) {
            HStack(spacing: 8) {
                Text(hours(of: next)).fixedSize()
                Text(next.title).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func hours(of programme: Programme) -> String {
        "\(MatchText.clock(programme.start)) – \(MatchText.clock(programme.end))"
    }
}

/// Canlı kanaldaki bilgi çubuğunun görünümü.
enum InfoBarStyle: String, CaseIterable, Identifiable {
    case simple, flow, corner, panel

    var id: Self { self }

    var name: String {
        switch self {
        case .simple: "Sade"
        case .flow: "Akış"
        case .corner: "Köşe"
        case .panel: "Panel"
        }
    }

    /// Görüntünün üstündeki en çok genişliği.
    fileprivate var width: CGFloat {
        switch self {
        case .simple, .flow: 560
        case .corner: 340
        case .panel: .infinity
        }
    }

    fileprivate var pictureSize: CGFloat { self == .corner ? 44 : 64 }
}

/// Programın ilerleme çizgisinin rengi.
enum GuideColor: String, CaseIterable, Identifiable {
    case app, cyan, gold, green, red, pink, white

    var id: Self { self }

    var name: String {
        switch self {
        case .app: "Uygulamanın rengi"
        case .cyan: "Camgöbeği"
        case .gold: "Altın"
        case .green: "Yeşil"
        case .red: "Kırmızı"
        case .pink: "Pembe"
        case .white: "Gri"
        }
    }

    var color: Color? {
        switch self {
        case .app: nil
        case .cyan: .cyan
        case .gold: Color(red: 0.92, green: 0.7, blue: 0.2)
        case .green: .green
        case .red: .red
        case .pink: .pink
        case .white: .gray
        }
    }
}
