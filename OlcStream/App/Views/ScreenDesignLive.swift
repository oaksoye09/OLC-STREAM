import StreamCore
import SwiftUI

extension EnvironmentValues {
    /// Canlı'da üstte açık olan kanal.
    @Entry var playingHere: MediaItem?
    /// Arama alanı gizliyken onu açar.
    @Entry var opensSearch: (@MainActor @Sendable () -> Void)?
}

/// Kanalın şimdiki ve sıradaki programını verir. Hızla kaydırılırken geçilen satırlar için sorulmaz.
struct ProgrammeRow<Content: View>: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @ViewBuilder let content: (Programme?, Programme?) -> Content
    @State private var programmes: [Programme] = []
    @State private var clock = Date.now

    var body: some View {
        let now = programmes.first { $0.start <= clock && $0.end > clock }
        let next = programmes.filter { $0.start > clock }.min { $0.start < $1.start }
        content(now, next)
            .task(id: item.id) {
                programmes = []
                try? await Task.sleep(for: .milliseconds(300))
                while !Task.isCancelled {
                    // Süren program bitmeden sunucuya yeniden sorulmaz.
                    if !programmes.contains(where: { $0.end > .now }) {
                        let found = await model.programmes(for: item)
                        guard !Task.isCancelled else { return }
                        programmes = found
                        // Yayın akışı olmayan kanal için bir daha sorulmaz.
                        if found.isEmpty { return }
                    }
                    clock = .now
                    try? await Task.sleep(for: .seconds(60))
                }
            }
    }
}

extension Programme {
    /// Programın geçen bölümü, 0 ile 1 arası.
    var elapsed: Double {
        let length = end.timeIntervalSince(start)
        return length > 0 ? min(1, max(0, Date.now.timeIntervalSince(start) / length)) : 0
    }

    var minutesLeft: Int { max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up))) }

    static func hour(_ date: Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}

/// Programın ne kadarının geçtiğini gösteren ince çizgi.
struct ElapsedLine: View {
    let programme: Programme
    let color: Color

    var body: some View {
        Capsule()
            .fill(color.opacity(0.22))
            .overlay {
                GeometryReader { space in Capsule().fill(color).frame(width: space.size.width * programme.elapsed) }
            }
            .frame(height: 2.5)
            .accessibilityHidden(true)
    }
}

/// Görüntünün altında açık kanalın programı. Her tasarımda kendi biçimindedir.
struct DesignedNow: View {
    @Environment(\.playingHere) private var playing
    let design: ScreenDesign

    var body: some View {
        // Mozaik'te bu bilgi görüntünün üstünde yazar.
        if let playing, design != .standard, design != .mosaic {
            UnlessFull(hides: true) {
                ProgrammeRow(item: playing) { now, next in
                    bar(playing, now, next)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func bar(_ item: MediaItem, _ now: Programme?, _ next: Programme?) -> some View {
        switch design {
        case .magazine: magazine(item, now)
        case .stage: stage(item, now, next)
        case .desk: plain(item, now, detail: next.map { tr("Sonra: \(Programme.hour($0.start)) \($0.title)") }, hasLogo: false)
        default: plain(item, now, detail: now.map { tr("\($0.minutesLeft) dk kaldı") }, hasLogo: true)
        }
    }

    private func stage(_ item: MediaItem, _ now: Programme?, _ next: Programme?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ChannelLogo(item: item, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                if let now {
                    Text(tr("\(item.shownName) · \(now.minutesLeft) dk kaldı")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(now?.title ?? item.shownName).font(.title2.bold()).lineLimit(1)
                if let now { ElapsedLine(programme: now, color: .white) }
                if let next {
                    Text(tr("Sonra: \(Programme.hour(next.start)) \(next.title)")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            NowButtons(item: item)
        }
    }

    private func plain(_ item: MediaItem, _ now: Programme?, detail: String?, hasLogo: Bool) -> some View {
        HStack(spacing: 12) {
            if hasLogo { ChannelLogo(item: item, size: 42) }
            VStack(alignment: .leading, spacing: 2) {
                Text(now?.title ?? item.shownName).font(.headline).lineLimit(1)
                let parts = [now == nil ? nil : item.shownName, detail].compactMap { $0 }
                if !parts.isEmpty { Text(parts.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            NowButtons(item: item)
        }
    }

    private func magazine(_ item: MediaItem, _ now: Programme?) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(tr("Canlı"))
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ScreenDesign.magazineRed)
                    let hours = now.map { "\(Programme.hour($0.start)) – \(Programme.hour($0.end))" }
                    Text([item.shownName, hours].compactMap { $0 }.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(now?.title ?? item.shownName)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            NowButtons(item: item)
        }
    }
}

/// Favori ve tam ekran.
private struct NowButtons: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 10) {
            FavoriteButton(item: item)
            FullScreenButton()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NowButtonStyle())
    }
}

private struct NowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(width: 44, height: 44)
            .background(.primary.opacity(configuration.isPressed ? 0.22 : 0.1), in: .circle)
            .contentShape(.circle)
    }
}

struct FullScreenButton: View {
    var body: some View {
        Button {
            // Basıldığı an geçer, boyu yavaş yavaş büyümez.
            var instantly = Transaction()
            instantly.disablesAnimations = true
            withTransaction(instantly) { ScreenShape.shared.fillsPortrait = true }
        } label: {
            Label(tr("Tam ekran"), systemImage: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44).contentShape(.rect)
        }
    }
}

struct ChannelLogo: View {
    let item: MediaItem
    let size: CGFloat

    var body: some View {
        Artwork(item: item)
            .padding(3)
            .frame(width: size, height: size)
            .background(.white.opacity(0.9), in: .rect(cornerRadius: size * 0.24))
            .clipShape(.rect(cornerRadius: size * 0.24))
            .accessibilityHidden(true)
    }
}

/// Dergi'nin en üstündeki başlık: günün vakti ve tarih.
struct MagazineTitle: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .firstTextBaseline) {
                Text(Self.name(of: context.date)).font(.system(.largeTitle, design: .serif, weight: .black))
                Spacer()
                Text(context.date, format: .dateTime.day().month(.wide).weekday(.wide).locale(AppLanguage.locale))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .accessibilityAddTraits(.isHeader)
    }

    private static func name(of date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: tr("Bu sabah")
        case 11..<17: tr("Bugün")
        case 17..<22: tr("Bu akşam")
        default: tr("Bu gece")
        }
    }
}

// MARK: - Satırlar

/// Sahne: siyah zeminde logo, kanal, program ve çizgisi.
struct StageChannels: View {
    let items: [MediaItem]
    let refresh: @MainActor () async -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) { ForEach(items) { StageRow(item: $0) } }
                .padding(.horizontal, 8)
        }
        .refreshable { await refresh() }
    }
}

private struct StageRow: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            ProgrammeRow(item: item) { now, _ in
                HStack(spacing: 12) {
                    ChannelLogo(item: item, size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.shownName).font(.headline).lineLimit(1)
                        if let now {
                            Text(now.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            ElapsedLine(programme: now, color: .white)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 60)
            .background(.white.opacity(isOpen ? 0.2 : 0), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// Dergi: program adı manşet, altında kanal ve sıradaki.
struct MagazineRow: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            ProgrammeRow(item: item) { now, next in
                HStack(spacing: 14) {
                    ChannelLogo(item: item, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(now?.title ?? item.shownName)
                            .font(.system(.headline, design: .serif, weight: .bold))
                            .foregroundStyle(isOpen ? ScreenDesign.magazineRed : Color.primary)
                            .lineLimit(1)
                        if let now {
                            let later = next.map { "\(Programme.hour($0.start)) \($0.title)" }
                            Text([item.shownName, later].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            ElapsedLine(programme: now, color: ScreenDesign.magazineRed)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 66)
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.15)).frame(height: 0.5) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// Masa: sık satırlar, sağda programın bitiş saati.
struct DeskChannelRow: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            ProgrammeRow(item: item) { now, _ in
                HStack(spacing: 12) {
                    ChannelLogo(item: item, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.shownName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let now { Text(now.title).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let now {
                        VStack(alignment: .trailing, spacing: 5) {
                            Text(Programme.hour(now.end)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            ElapsedLine(programme: now, color: .blue).frame(width: 52)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
            .background { if isOpen { Rectangle().fill(.blue.opacity(0.4)) } }
            .overlay(alignment: .bottom) { Divider().padding(.leading, 60) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// Mozaik: renkli karo, koyu bölüm programın geçen süresidir.
struct MosaicChannelTile: View {
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem
    let color: Color

    var body: some View {
        let isOpen = item.id == channelHere
        MediaLink(item: item) {
            ProgrammeRow(item: item) { now, _ in
                VStack(alignment: .leading, spacing: 2) {
                    ChannelLogo(item: item, size: 36)
                    Spacer(minLength: 4)
                    Text(now?.title ?? item.shownName).font(.subheadline.bold()).lineLimit(1)
                    if now != nil { Text(item.shownName).font(.caption).opacity(0.8).lineLimit(1) }
                }
                .foregroundStyle(.white)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background {
                    GeometryReader { space in
                        Rectangle().fill(.black.opacity(0.22)).frame(width: space.size.width * (now?.elapsed ?? 0))
                    }
                }
            }
            .frame(height: 112)
            .background(color)
            .cardShape(20)
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: isOpen ? 3 : 0) }
        }
        .buttonStyle(.card)
        .modifier(RowMenu(item: item))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

// MARK: - Zaman

/// Kanalların yayını saat çizgisinde, logolar solda sabit. Kırmızı çizgi şu andır, oklar sonraki saatlere götürür.
struct TimeChannels: View {
    /// Ekrana sığan süre, şu andan önce görünen bölüm ve bir okun atladığı süre, saniye.
    fileprivate static var span: Double { 105 * 60 }
    private static var past: Double { 4 * 60 }
    private static var jump: Double { 90 * 60 }
    fileprivate static var logos: CGFloat { 50 }

    let items: [MediaItem]
    let refresh: @MainActor () async -> Void
    @State private var step = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let start = context.date.addingTimeInterval(Double(step) * Self.jump - Self.past)
            VStack(spacing: 0) {
                hours(from: start, now: context.date)
                ScrollView {
                    LazyVStack(spacing: 6) { ForEach(items) { TimeRow(item: $0, start: start) } }
                        .padding(.vertical, 4)
                }
                .refreshable { await refresh() }
            }
            .overlay { if step == 0 { nowLine } }
        }
        .padding(.horizontal, 12)
    }

    private func hours(from start: Date, now: Date) -> some View {
        HStack(spacing: 0) {
            arrow(tr("Önceki saatler"), "chevron.left") { step -= 1 }.opacity(step == 0 ? 0.3 : 1).disabled(step == 0)
            marks(from: start, now: now)
            arrow(tr("Sonraki saatler"), "chevron.right") { step += 1 }.disabled(step == 7)
        }
        .frame(height: 40)
    }

    private func arrow(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.footnote.bold())
                .frame(width: Self.logos, height: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Yarım saat başları. Sağdaki ok son bölümün üstünde durduğu için oran bütün satıra göredir.
    private func marks(from start: Date, now: Date) -> some View {
        let half = 30.0 * 60
        let first = (start.timeIntervalSinceReferenceDate / half).rounded(.up) * half
        let marks = (0..<4).map { Date(timeIntervalSinceReferenceDate: first + Double($0) * half) }
        return GeometryReader { space in
            let width = space.size.width + Self.logos
            ForEach(marks, id: \.self) { mark in
                let x = mark.timeIntervalSince(start) / Self.span * width
                // Şimdiki saatin altında kalan yazılmaz.
                if x < space.size.width - 36, step > 0 || x > 62 {
                    Text(Programme.hour(mark)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).offset(x: x, y: 12)
                }
            }
            if step == 0 {
                Text(Programme.hour(now))
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.red, in: .rect(cornerRadius: 6))
                    .offset(y: 9)
            }
        }
        .accessibilityHidden(true)
    }

    private var nowLine: some View {
        GeometryReader { space in
            Rectangle()
                .fill(.red)
                .frame(width: 2)
                .offset(x: Self.logos + Self.past / Self.span * (space.size.width - Self.logos))
        }
        .padding(.top, 34)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TimeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.channelHere) private var channelHere
    let item: MediaItem
    let start: Date
    @State private var programmes: [Programme] = []

    private var end: Date { start.addingTimeInterval(TimeChannels.span) }

    var body: some View {
        let isOpen = item.id == channelHere
        let shown = programmes.filter { $0.end > start && $0.start < end }
        MediaLink(item: item) {
            HStack(spacing: 0) {
                ChannelLogo(item: item, size: 40).frame(width: TimeChannels.logos, alignment: .leading)
                bars(shown, isOpen: isOpen)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(RowMenu(item: item))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.shownName)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .task(id: item.id) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let found = await model.programmes(for: item)
            if !Task.isCancelled { programmes = found }
        }
    }

    private func bars(_ shown: [Programme], isOpen: Bool) -> some View {
        GeometryReader { space in
            if shown.isEmpty {
                bar(item.shownName, tr("Yayın akışı yok"), width: space.size.width, opacity: isOpen ? 0.3 : 0.08)
            } else {
                ForEach(shown, id: \.self) { programme in
                    let from = max(0, programme.start.timeIntervalSince(start)) / TimeChannels.span * space.size.width
                    let to = min(TimeChannels.span, programme.end.timeIntervalSince(start)) / TimeChannels.span * space.size.width
                    let isNow = programme.start <= .now && programme.end > .now
                    let hour = isNow ? tr("Bitiş \(Programme.hour(programme.end))") : Programme.hour(programme.start)
                    bar(programme.title, hour, width: max(2, to - from - 3), opacity: isNow ? (isOpen ? 0.5 : 0.28) : 0.12)
                        .offset(x: from)
                }
            }
        }
        .frame(height: 46)
    }

    private func bar(_ title: String, _ detail: String, width: CGFloat, opacity: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            // Birkaç dakikalık programa yazı sığmaz.
            if width > 24 {
                Text(title).font(.footnote.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, width > 24 ? 8 : 0)
        .frame(width: width, height: 46, alignment: .leading)
        .background(Color(red: 0.25, green: 0.8, blue: 0.62).opacity(opacity), in: .rect(cornerRadius: 8))
        .clipped()
    }
}
