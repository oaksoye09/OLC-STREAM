import AppIntents
import CoreLocation
import MapKit
import StreamCore
import SwiftUI
import WidgetKit

/// Yalnızca yeri seçilen widget'ların ayarı.
struct PlaceChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Konum"

    @Parameter(title: "Konum")
    var location: WeatherPlace?
}

// MARK: - Gelgit

struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "gelgit", intent: PlaceChoice.self, provider: TideProvider()) { entry in
            TideWidgetView(entry: entry).widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Gelgit"))
        .description(tr("Sana en yakın denizin yüksekliği, sıradaki yükselişi ve alçalışı. Türkiye'de gelgit azdır, değişim birkaç santimetre olabilir."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TideEntry: TimelineEntry {
    let date: Date
    var place = SkySpot()
    var tide: Tide?
    var emptyText = ""
}

struct TideProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TideEntry { TideEntry(date: .now) }

    func snapshot(for choice: PlaceChoice, in context: Context) async -> TideEntry { await entry(for: choice) }

    func timeline(for choice: PlaceChoice, in context: Context) async -> Timeline<TideEntry> {
        let entry = await entry(for: choice)
        guard entry.tide != nil else { return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))) }
        let entries = (0..<12).map { step in
            TideEntry(date: entry.date.addingTimeInterval(Double(step) * 30 * 60), place: entry.place, tide: entry.tide)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entry(for choice: PlaceChoice) async -> TideEntry {
        await inTime(or: TideEntry(date: .now, emptyText: tr("Deniz yüksekliği alınamadı"))) { await load(choice) }
    }

    private func load(_ choice: PlaceChoice) async -> TideEntry {
        let place = await SkySpot.find(choice.location ?? .current)
        var entry = TideEntry(date: .now, place: place, emptyText: place.emptyText)
        guard let spot = place.spot else { return entry }
        do {
            entry.tide = try await Tide.load(latitude: spot.latitude, longitude: spot.longitude, http: WidgetFetcher())
            entry.emptyText = tr("Yakında deniz yok. Uzun bas, kıyıda bir yer seç")
        } catch {
            entry.emptyText = tr("Deniz yüksekliği alınamadı")
        }
        return entry
    }
}

private struct TideWidgetView: View {
    let entry: TideEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let tide = entry.tide, let height = tide.height(at: entry.date) {
                VStack(alignment: .leading, spacing: 4) {
                    top(tide, height)
                    curve(tide)
                    if family == .systemLarge { list(tide) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.white)
            } else {
                SkyEmpty(symbol: "water.waves", text: entry.emptyText).environment(\.colorScheme, .dark)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.3, blue: 0.5), Color(red: 0.05, green: 0.5, blue: 0.58)], startPoint: .top, endPoint: .bottom)
        }
    }

    private func top(_ tide: Tide, _ height: Double) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(entry.place.name ?? "")
                    if entry.place.isHere { Image(systemName: "location.fill").imageScale(.small).accessibilityLabel(tr("Mevcut konum")) }
                }
                .font(.caption.weight(.semibold))
                Text(meters(height)).font(.title2.weight(.semibold))
                if let isRising = tide.isRising(at: entry.date) {
                    Label(isRising ? tr("Yükseliyor") : tr("Alçalıyor"), systemImage: isRising ? "arrow.up" : "arrow.down")
                        .font(.caption.weight(.medium))
                }
                if family == .systemSmall, let next = tide.next(after: entry.date) {
                    Text("\(next.isHigh ? tr("En yüksek") : tr("En alçak")) \(entry.place.clock(next.date))").font(.caption2).opacity(0.85)
                }
            }
            Spacer(minLength: 0)
            if family != .systemSmall {
                VStack(alignment: .trailing, spacing: 4) {
                    ForEach(Array(tide.turns.filter { $0.date > entry.date }.prefix(2))) { turn in
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(turn.isHigh ? tr("En yüksek") : tr("En alçak")).font(.caption2).opacity(0.8)
                            Text("\(entry.place.clock(turn.date)) · \(meters(turn.height))").font(.caption.weight(.semibold))
                        }
                    }
                }
            }
        }
    }

    /// Bugünün gece yarısından yarın gece yarısına. Nokta şimdiki yerdir.
    private func curve(_ tide: Tide) -> some View {
        let day = entry.place.day(entry.date)
        let points = tide.points(from: day.start, hours: 24)
        let low = points.map(\.height).min() ?? 0
        let high = max(points.map(\.height).max() ?? 1, low + 0.01)
        return GeometryReader { space in
            let size = space.size
            let place = { (date: Date, height: Double) -> CGPoint in
                CGPoint(
                    x: size.width * date.timeIntervalSince(day.start) / day.duration,
                    y: 7 + (size.height - 14) * (1 - (height - low) / (high - low)))
            }
            let line = Path { path in
                for (index, point) in points.enumerated() {
                    if index == 0 { path.move(to: place(point.date, point.height)) } else { path.addLine(to: place(point.date, point.height)) }
                }
            }
            Path { path in
                path.addPath(line)
                path.addLine(to: CGPoint(x: line.currentPoint?.x ?? size.width, y: size.height))
                path.addLine(to: CGPoint(x: points.first.map { place($0.date, $0.height).x } ?? 0, y: size.height))
                path.closeSubpath()
            }
            .fill(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom))
            line.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let height = tide.height(at: entry.date) {
                Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2).position(place(entry.date, height))
            }
        }
        .accessibilityHidden(true)
    }

    private func list(_ tide: Tide) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(tide.turns.filter { $0.date > entry.date }.prefix(5))) { turn in
                HStack {
                    Image(systemName: turn.isHigh ? "arrow.up.to.line" : "arrow.down.to.line").frame(width: 20)
                    Text(turn.isHigh ? tr("En yüksek") : tr("En alçak"))
                    Spacer()
                    Text(turn.date.formatted(entry.place.style.weekday(.abbreviated)))
                    Text(entry.place.clock(turn.date))
                    Text(meters(turn.height)).fontWeight(.semibold).frame(width: 70, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text(tr("Kıyıya uzaklık yaklaşık \(Int(tide.distance.rounded())) km · Open-Meteo")).font(.caption2).opacity(0.75)
        }
        .font(.footnote)
        .padding(.top, 6)
    }

    private func meters(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(2)).locale(AppLanguage.locale))) m"
    }
}

// MARK: - Fırtına

struct StormWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "firtina", provider: StormProvider()) { entry in
            StormWidgetView(entry: entry).widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Fırtına takibi"))
        .description(tr("Dünyadaki en kuvvetli kasırganın yolu ve beklenen rotası. Süren yoksa en son biten görünür."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct StormEntry: TimelineEntry {
    let date: Date
    var storm: Storm?
    /// Aynı anda süren öbür fırtınalar.
    var others = 0
    var picture: UIImage?
    var emptyText = tr("Fırtına bilgisi alınamadı")
}

struct StormProvider: TimelineProvider {
    func placeholder(in context: Context) -> StormEntry { StormEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (StormEntry) -> Void) {
        let size = context.displaySize
        Task { completion(await entry(size)) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<StormEntry>) -> Void) {
        let size = context.displaySize
        Task {
            let entry = await entry(size)
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(entry.storm == nil ? 30 * 60 : 3 * 3600))))
        }
    }

    private func entry(_ size: CGSize) async -> StormEntry {
        await inTime(or: StormEntry(date: .now)) { await load(size) }
    }

    private func load(_ size: CGSize) async -> StormEntry {
        var entry = StormEntry(date: .now)
        guard let storms = try? await Storm.latest(http: WidgetFetcher()) else { return entry }
        guard let storm = storms.first else {
            entry.emptyText = tr("Son 30 günde kasırga yok")
            return entry
        }
        entry.storm = storm
        entry.others = storms.count - 1
        let track = try? await storm.track(http: WidgetFetcher())
        entry.picture = await StormPicture.make(storm, track: track, size: size)
        return entry
    }
}

private enum StormPicture {
    @MainActor
    static func make(_ storm: Storm, track: Storm.Track?, size: CGSize) async -> UIImage? {
        let center = CLLocationCoordinate2D(latitude: storm.latitude, longitude: storm.longitude)
        let ends = (track.map { $0.past + $0.forecast + $0.cone } ?? []).map { near($0, center) }
        let options = MKMapSnapshotter.Options()
        options.mapRect = area(ends + [center], size: size)
        options.size = size
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.displayScale = 2
        }
        let map = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = map
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        func path(_ spots: [Storm.Spot]) -> UIBezierPath {
            let path = UIBezierPath()
            for (index, spot) in spots.enumerated() {
                let point = snapshot.point(for: near(spot, center))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            return path
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            snapshot.image.draw(at: .zero)
            if let track {
                if storm.isActive, !track.cone.isEmpty {
                    let cone = path(track.cone)
                    cone.close()
                    UIColor.white.withAlphaComponent(0.22).setFill()
                    cone.fill()
                }
                UIColor.systemOrange.setStroke()
                path(track.past).stroke()
                let forecast = path(track.forecast)
                forecast.setLineDash([2, 6], count: 2, phase: 0)
                UIColor.white.setStroke()
                forecast.stroke()
            }
            let now = track?.now.map { near($0, center) } ?? center
            let point = snapshot.point(for: now)
            let side: CGFloat = 26
            UIColor.systemRed.setFill()
            UIBezierPath(ovalIn: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)).fill()
            UIImage(systemName: "hurricane")?.withTintColor(.white, renderingMode: .alwaysOriginal)
                .draw(in: CGRect(x: point.x - side / 3, y: point.y - side / 3, width: side * 2 / 3, height: side * 2 / 3))
        }
    }

    /// Yol tarih değiştirme çizgisini geçerse harita dünyayı dolaşmasın.
    private static func near(_ spot: Storm.Spot, _ center: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        var longitude = spot.longitude
        if longitude - center.longitude > 180 { longitude -= 360 }
        if longitude - center.longitude < -180 { longitude += 360 }
        return CLLocationCoordinate2D(latitude: spot.latitude, longitude: longitude)
    }

    private static func area(_ spots: [CLLocationCoordinate2D], size: CGSize) -> MKMapRect {
        let world = MKMapSize.world.width
        // Çizgiyi geçen boylamlar haritanın dışına taşar, kenarda tutulur.
        let points = spots.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: min(180, max(-180, $0.longitude)))) }
        let left = points.map(\.x).min() ?? 0
        let right = points.map(\.x).max() ?? world
        let top = points.map(\.y).min() ?? 0
        let bottom = points.map(\.y).max() ?? world
        // Kenarlarda pay kalsın, tek noktada da kıyılar görünsün.
        var width = max((right - left) * 1.4, world / 14)
        var height = max((bottom - top) * 1.6, world / 14)
        let shape = size.width / size.height
        if width / height < shape { width = height * shape } else { height = width / shape }
        return MKMapRect(x: (left + right - width) / 2, y: (top + bottom - height) / 2, width: width, height: height)
    }
}

private struct StormWidgetView: View {
    let entry: StormEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let storm = entry.storm {
            VStack(alignment: .leading, spacing: 1) {
                Label(storm.name, systemImage: "hurricane").font(.headline).lineLimit(1).minimumScaleFactor(0.6)
                Text(status(storm)).font(.caption.weight(.medium))
                if family != .systemSmall, entry.others > 0 { Text(tr("Süren \(entry.others) fırtına daha var")).font(.caption2) }
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    if let wind = storm.wind {
                        Text(family == .systemSmall ? tr("\(Int(wind.rounded())) km/sa") : tr("En yüksek rüzgâr \(Int(wind.rounded())) km/sa"))
                            .font(.caption.weight(.semibold))
                            .accessibilityLabel(tr("En yüksek rüzgâr saatte \(Int(wind.rounded())) kilometre"))
                    }
                    Spacer(minLength: 4)
                    Text(verbatim: "GDACS").font(.caption2)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 3)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) {
                if let picture = entry.picture {
                    Image(uiImage: picture).resizable().scaledToFill().accessibilityLabel(tr("Fırtınanın yolu"))
                } else {
                    Color(red: 0.1, green: 0.14, blue: 0.22)
                }
            }
        } else {
            SkyEmpty(symbol: "hurricane", text: entry.emptyText).padding().containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
    }

    private func status(_ storm: Storm) -> String {
        if storm.isActive { return tr("Sürüyor") }
        let day = storm.end.map { $0.formatted(Date.FormatStyle(locale: AppLanguage.locale).day().month(.wide)) }
        return day.map { tr("Şu an süren yok · son görülme \($0)") } ?? tr("Şu an süren yok")
    }
}
