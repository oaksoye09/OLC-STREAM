import StreamCore
import SwiftUI

/// Görüntünün üstündeki yazılara dokununca açılan ayar.
enum QuickSetting: String, Identifiable {
    case engine, source, channels, programmes, video, audio, stability, enhancement, weather

    var id: Self { self }

    init(_ part: StreamFacts.Part) {
        switch part {
        case .size: self = .source
        case .rate: self = .enhancement
        case .video: self = .video
        case .audio: self = .audio
        case .bitrate: self = .stability
        }
    }
}

extension View {
    /// Dokununca `setting` ayarını açar. `pick` verilmezse yalnızca yazıdır.
    @ViewBuilder
    func opens(_ setting: QuickSetting, _ pick: ((QuickSetting) -> Void)?) -> some View {
        if let pick {
            // Yazılar küçüktür, dokunma yeri üstten ve alttan taşar.
            contentShape(Rectangle().inset(by: -5))
                .onTapGesture { pick(setting) }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { pick(setting) }
        } else {
            self
        }
    }
}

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
    /// Ayarlardaki örneklerde seçili görünüm yerine bu çizilir.
    var sample: InfoBarStyle?
    /// Yazılara dokununca çağrılır.
    var pick: ((QuickSetting) -> Void)?
    @AppStorage(LiveSettings.infoStyle) private var chosen = InfoBarStyle.flow
    @AppStorage(LiveSettings.guideColor) private var color = GuideColor.app

    private var style: InfoBarStyle { sample ?? chosen }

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
                if style != .simple { picture(at: timeline.date).opens(.channels, pick) }
                VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                    HStack(spacing: 8) {
                        if let number { Text("\(number)").monospacedDigit().foregroundStyle(.secondary) }
                        Text(channel.name)
                    }
                    .font(.headline)
                    .lineLimit(1)
                    .opens(.channels, pick)
                    let lines = [source].compactMap { $0 } + (style == .flow || style == .panel ? details : [])
                    if !lines.isEmpty {
                        Text(lines.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .opens(.source, pick)
                    }
                    if style == .flow || style == .panel { measures }
                    guide(at: timeline.date).opens(.programmes, pick)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func picture(at now: Date) -> some View {
        let side: CGFloat = isCompact ? 44 : style.pictureSize
        if style == .corner, !isCompact {
            // Köşe'de programın ne kadarının geçtiğini resmin çevresindeki halka gösterir.
            Artwork(item: channel)
                .frame(width: side, height: side)
                .clipShape(.circle)
                .padding(5)
                .overlay {
                    if let current = programme(at: now) {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: progress(of: current, at: now))
                            .stroke(color.color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .accessibilityHidden(true)
        } else {
            Artwork(item: channel)
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)
        }
    }

    private func programme(at now: Date) -> Programme? {
        programmes.first { $0.start <= now && now < $0.end }
    }

    private func progress(of programme: Programme, at now: Date) -> Double {
        now.timeIntervalSince(programme.start) / programme.end.timeIntervalSince(programme.start)
    }

    @ViewBuilder private var measures: some View {
        let parts = facts().parts
        if !parts.isEmpty {
            // Hepsi sığmazsa iyileştirmenin yalnızca simgesi kalır, yazılar yarım kesilmez.
            ViewThatFits(in: .horizontal) {
                row(of: parts, enhancement: enhancement).fixedSize()
                row(of: parts, enhancement: enhancement.map { _ in "" }).fixedSize()
                row(of: parts, enhancement: enhancement.map { _ in "" })
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private func row(of parts: [StreamFacts.Fact], enhancement: String?) -> some View {
        HStack(spacing: 5) {
            if let enhancement {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    if !enhancement.isEmpty { Text(enhancement) }
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(.black)
                .background(.white.opacity(0.9), in: .rect(cornerRadius: 5))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(PictureEnhancement.name) \(self.enhancement ?? "")")
                .opens(.enhancement, pick)
            }
            ForEach(parts) { part in
                Text(part.label)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.fill.secondary, in: .rect(cornerRadius: 5))
                    .opens(QuickSetting(part.id), pick)
            }
        }
    }

    @ViewBuilder
    private func guide(at now: Date) -> some View {
        let strip = style == .flow && !isCompact ? upcoming(at: now) : []
        if strip.count > 1 {
            ProgrammeStrip(programmes: strip, now: now, tint: color.color)
        } else {
            lines(at: now)
        }
    }

    /// Şimdiki program ve ardından gelen en çok iki program.
    private func upcoming(at now: Date) -> [Programme] {
        guard programme(at: now) != nil else { return [] }
        return Array(programmes.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(3))
    }

    @ViewBuilder
    private func lines(at now: Date) -> some View {
        if let current = programme(at: now) {
            HStack(spacing: 8) {
                Text(current.title).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                Text(hours(of: current)).foregroundStyle(.secondary).fixedSize()
                Text(tr("\(max(Int(current.end.timeIntervalSince(now) / 60), 1)) dk"))
                    .fontWeight(.semibold)
                    .fixedSize()
                    .accessibilityLabel(tr("\(max(Int(current.end.timeIntervalSince(now) / 60), 1)) dakika kaldı"))
            }
            .font(.subheadline)
            if style != .corner || isCompact {
                ProgressView(value: progress(of: current, at: now))
                    .tint(color.color)
                    .accessibilityHidden(true)
            }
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

/// Şimdiki ve sıradaki programlar yan yana kutularda. Şimdikinin geçen kısmı renklidir.
private struct ProgrammeStrip: View {
    let programmes: [Programme]
    let now: Date
    let tint: Color?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(programmes, id: \.start) { programme in
                let isCurrent = programme.start <= now
                VStack(alignment: .leading, spacing: 2) {
                    Text(programme.title).font(.caption.weight(.semibold)).lineLimit(1)
                    Text("\(MatchText.clock(programme.start)) – \(MatchText.clock(programme.end))")
                        .font(.caption2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    GeometryReader { box in
                        Rectangle().fill(.white.opacity(0.14))
                        if isCurrent {
                            Rectangle()
                                .fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                                .opacity(0.55)
                                .frame(width: box.size.width * passed(of: programme))
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: 7))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func passed(of programme: Programme) -> Double {
        min(max(now.timeIntervalSince(programme.start) / programme.end.timeIntervalSince(programme.start), 0), 1)
    }
}

/// Canlı kanaldaki bilgi çubuğunun görünümü.
enum InfoBarStyle: String, CaseIterable, Identifiable {
    case simple, flow, corner, panel

    var id: Self { self }

    var name: String {
        switch self {
        case .simple: tr("Sade")
        case .flow: tr("Akış")
        case .corner: tr("Köşe")
        case .panel: tr("Panel")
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
        case .app: tr("Uygulamanın rengi")
        case .cyan: tr("Camgöbeği")
        case .gold: tr("Altın")
        case .green: tr("Yeşil")
        case .red: tr("Kırmızı")
        case .pink: tr("Pembe")
        case .white: tr("Gri")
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
