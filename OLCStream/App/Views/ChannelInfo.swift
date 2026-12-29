import StreamCore
import SwiftUI

/// Açık kanalın bilgileri: adı, hesabı, kategorisi, yayının ölçüleri, şimdiki ve sıradaki program.
struct ChannelInfo: View {
    let channel: MediaItem
    /// Kategorisindeki sırası.
    let number: Int?
    let details: [String]
    let programmes: [Programme]
    /// Yayının ölçüleri oynarken değişir, bu yüzden her seferinde yeniden sorulur.
    let facts: @MainActor () -> StreamFacts

    var body: some View {
        TimelineView(.periodic(from: .now, by: 3)) { timeline in
            HStack(spacing: 14) {
                Artwork(item: channel)
                    .frame(width: 64, height: 64)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if let number { Text("\(number)").monospacedDigit().foregroundStyle(.secondary) }
                        Text(channel.name)
                    }
                    .font(.headline)
                    .lineLimit(1)
                    if !details.isEmpty {
                        Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    measures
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
                .accessibilityHidden(true)
        }
        if let next = programmes.filter({ $0.start > now }).min(by: { $0.start < $1.start }) {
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
