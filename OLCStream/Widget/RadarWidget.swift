import AppIntents
import CoreLocation
import MapKit
import StreamCore
import SwiftUI
import WidgetKit

/// Bulunulan veya yazılan yerin çevresindeki son yağış radarı.
struct RadarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "radar", intent: RadarChoice.self, provider: RadarProvider()) { entry in
            RadarWidgetView(entry: entry).widgetURL(URL(string: "olcstream://sayfa/radar"))
        }
        .configurationDisplayName("Hava radarı")
        .description("Çevrendeki yağmur ve kar bulutları. Dokununca radarın son iki saati açılır.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct RadarChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hava radarı"

    @Parameter(title: "Otomatik konum", default: true)
    var isAutomatic: Bool

    @Parameter(title: "İl, ilçe veya bölge")
    var place: String?

    static var parameterSummary: some ParameterSummary {
        When(\.$isAutomatic, .equalTo, true) {
            Summary { \.$isAutomatic }
        } otherwise: {
            Summary {
                \.$isAutomatic
                \.$place
            }
        }
    }
}

struct RadarEntry: TimelineEntry {
    let date: Date
    var picture: UIImage?
    /// Radar görüntüsünün saati.
    var time: Date?
    var emptyText = "Radar alınamadı"
}

struct RadarProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadarEntry { RadarEntry(date: .now) }

    func snapshot(for choice: RadarChoice, in context: Context) async -> RadarEntry { await entry(for: choice, size: context.displaySize) }

    func timeline(for choice: RadarChoice, in context: Context) async -> Timeline<RadarEntry> {
        Timeline(entries: [await entry(for: choice, size: context.displaySize)], policy: .after(.now.addingTimeInterval(20 * 60)))
    }

    private func entry(for choice: RadarChoice, size: CGSize) async -> RadarEntry {
        var entry = RadarEntry(date: .now)
        var location: CLLocation?
        if choice.isAutomatic { location = await WidgetLocation.current() }
        if location == nil, let place = choice.place?.trimmingCharacters(in: .whitespaces), !place.isEmpty {
            location = try? await CLGeocoder().geocodeAddressString(place).first?.location
        }
        guard let location else {
            entry.emptyText = "Konum alınamadı. Uzun bas, Widget'ı Düzenle'den yerini yaz"
            return entry
        }
        guard let frame = try? await WeatherRadar.load(http: WidgetFetcher()).frames.last else { return entry }
        entry.picture = await RadarPicture.make(frame, around: location.coordinate, size: size)
        entry.time = frame.date
        return entry
    }
}

private enum RadarPicture {
    @MainActor
    static func make(_ frame: WeatherRadar.Frame, around center: CLLocationCoordinate2D, size: CGSize) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        // Kısa kenar yaklaşık 260 kilometre.
        let meters = 260_000 / min(size.width, size.height)
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: meters * size.height, longitudinalMeters: meters * size.width)
        options.size = size
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.displayScale = 2
        }
        let map = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = map
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        // Görünen alanın karşılıklı köşelerinden dünya karesindeki yeri bulunur.
        let world = MKMapSize.world.width
        let middle = MKMapPoint(center)
        let reach = MKMapPointsPerMeterAtLatitude(center.latitude) * meters
        let count = 1 << WeatherRadar.Tile.deepest
        let side = world / Double(count)
        let xs = Int((middle.x - reach * size.width) / side)...Int((middle.x + reach * size.width) / side)
        let ys = Int((middle.y - reach * size.height) / side)...Int((middle.y + reach * size.height) / side)
        var tiles: [(place: CGRect, picture: UIImage)] = []
        for x in xs {
            for y in ys where y >= 0 && y < count {
                let start = snapshot.point(for: MKMapPoint(x: Double(x) * side, y: Double(y) * side).coordinate)
                let end = snapshot.point(for: MKMapPoint(x: Double(x + 1) * side, y: Double(y + 1) * side).coordinate)
                let place = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
                guard place.intersects(CGRect(origin: .zero, size: size)),
                    let url = frame.url(WeatherRadar.Tile(z: WeatherRadar.Tile.deepest, x: (x + count) % count, y: y)),
                    let data = try? await WidgetFetcher().data(for: HTTPRequest(url: url)), let picture = UIImage(data: data)
                else { continue }
                tiles.append((place, picture))
            }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            snapshot.image.draw(at: .zero)
            for tile in tiles { tile.picture.draw(in: tile.place, blendMode: .normal, alpha: 0.75) }
            let point = snapshot.point(for: center)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)).fill()
            UIColor.systemBlue.setFill()
            UIBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)).fill()
        }
    }
}

private struct RadarWidgetView: View {
    let entry: RadarEntry

    var body: some View {
        if let picture = entry.picture {
            HStack {
                Text(verbatim: "RainViewer")
                Spacer()
                if let time = entry.time { Label(time.formatted(date: .omitted, time: .shortened), systemImage: "clock") }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 2)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .containerBackground(for: .widget) {
                Image(uiImage: picture).resizable().scaledToFill().accessibilityLabel("Yağış radarı")
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "cloud.rain").font(.title2)
                Text(entry.emptyText).font(.caption2)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .padding()
            .containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
    }
}
