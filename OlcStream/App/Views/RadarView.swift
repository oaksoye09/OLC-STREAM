import MapKit
import StreamCore
import SwiftUI

/// Son iki saatin yağış radarı, harita üstünde oynatılır.
struct RadarView: View {
    let latitude: Double
    let longitude: Double
    @State private var frames: [WeatherRadar.Frame] = []
    @State private var index = 0
    @State private var isPlaying = false
    @State private var failed = false
    /// Son karede yakında yağış yok. Boş harita bozuk sanılmasın diye yazılır. Kare alınamadıysa boştur.
    @State private var isDry: Bool?
    @State private var showsNotes = true
    @Environment(WeatherModel.self) private var model

    var body: some View {
        RadarMap(latitude: latitude, longitude: longitude, frames: frames, index: index)
            .ignoresSafeArea(edges: .horizontal)
            .overlay {
                if failed {
                    ContentUnavailableView {
                        Label(tr("Radar alınamadı"), systemImage: "cloud.rain")
                    } actions: {
                        Button(tr("Yeniden dene")) { Task { await load() } }
                    }
                    .background(.regularMaterial)
                }
            }
            .overlay(alignment: .top) {
                if !failed { notes }
            }
            .safeAreaInset(edge: .bottom) { if !frames.isEmpty { controls } }
            .navigationTitle(tr("Hava radarı"))
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .task(id: isPlaying) {
                while isPlaying, !Task.isCancelled {
                    let isLast = index >= frames.count - 1
                    guard (try? await Task.sleep(for: .seconds(isLast ? 1.6 : 0.6))) != nil else { return }
                    index = isLast ? 0 : index + 1
                }
            }
    }

    /// Dokununca yalnızca ilk satır kalır, harita açılır.
    @ViewBuilder
    private var notes: some View {
        let all = RadarNote.list(weather: model.weather, details: model.details, isDry: isDry, time: { time($0) })
        if !all.isEmpty {
            Button { withAnimation(.snappy) { showsNotes.toggle() } } label: {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(showsNotes ? all : Array(all.prefix(1))) { note in
                            HStack(spacing: 8) {
                                Image(systemName: note.symbol).foregroundStyle(note.isWarning ? Color.orange : .secondary).frame(width: 24)
                                Text(note.text).multilineTextAlignment(.leading)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: showsNotes ? "chevron.up" : "chevron.down").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 3)
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(.regularMaterial, in: .rect(cornerRadius: 20))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .accessibilityHint(showsNotes ? tr("Kısaltır") : tr("Hepsini gösterir"))
        }
    }

    private func time(_ date: Date) -> String {
        var calendar = Calendar.current
        calendar.timeZone = model.details?.timeZone ?? .current
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        let isToday = calendar.isDate(date, inSameDayAs: .now)
        return (isToday ? "" : tr("yarın ")) + date.formatted(style)
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Button(isPlaying ? tr("Durdur") : tr("Oynat"), systemImage: isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                Slider(
                    value: Binding(
                        get: { Double(index) },
                        set: {
                            isPlaying = false
                            index = Int($0.rounded())
                        }), in: 0...Double(max(1, frames.count - 1)), step: 1
                ) {
                    Text(tr("Radar saati"))
                }
                if frames.indices.contains(index) {
                    Text(frames[index].date, format: .dateTime.hour().minute()).font(.headline.monospacedDigit())
                }
            }
            HStack {
                Text(tr("Mavi hafif, sarı ve kırmızı kuvvetli yağış."))
                Spacer()
                Link("RainViewer", destination: URL(string: "https://www.rainviewer.com/")!)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private func load() async {
        failed = false
        guard let all = try? await WeatherRadar.load(http: URLSessionFetcher()).frames, !all.isEmpty else {
            failed = frames.isEmpty
            return
        }
        // Kaynağı yormamak için yirmi dakikada bir kare, sonuncusu en yenisi.
        frames = all.enumerated().filter { (all.count - 1 - $0.offset) % 2 == 0 }.map(\.element)
        index = frames.count - 1
        if let last = frames.last { isDry = await RadarTiles.isDry(last, latitude: latitude, longitude: longitude) }
    }
}

private struct RadarMap: UIViewRepresentable {
    let latitude: Double
    let longitude: Double
    let frames: [WeatherRadar.Frame]
    let index: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let look = MKStandardMapConfiguration(emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.isPitchEnabled = false
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        map.region = MKCoordinateRegion(center: center, latitudinalMeters: 450_000, longitudinalMeters: 450_000)
        let pin = MKPointAnnotation()
        pin.coordinate = center
        map.addAnnotation(pin)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.show(frames, index: index, on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var overlays: [RadarOverlay] = []
        private var shown = 0

        func show(_ frames: [WeatherRadar.Frame], index: Int, on map: MKMapView) {
            shown = index
            if overlays.map(\.frame) != frames {
                map.removeOverlays(overlays)
                overlays = frames.map(RadarOverlay.init)
                map.addOverlays(overlays, level: .aboveRoads)
            }
            for (position, overlay) in overlays.enumerated() {
                (map.renderer(for: overlay) as? MKTileOverlayRenderer)?.alpha = position == index ? 0.75 : 0
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let overlay = overlay as? RadarOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKTileOverlayRenderer(tileOverlay: overlay)
            renderer.alpha = overlays.firstIndex(of: overlay) == shown ? 0.75 : 0
            return renderer
        }
    }
}

private final class RadarOverlay: MKTileOverlay {
    let frame: WeatherRadar.Frame

    init(_ frame: WeatherRadar.Frame) {
        self.frame = frame
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 512, height: 512)
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath) async throws -> Data {
        let source = WeatherRadar.Tile(z: path.z, x: path.x, y: path.y).source
        guard let url = frame.url(source.tile) else { throw URLError(.badURL) }
        let data = try await RadarTiles.shared.data(from: url)
        guard source.size < 1, let picture = UIImage(data: data)?.cgImage else { return data }
        // Radarın vermediği yakınlıkta üst karenin bir parçası büyütülür.
        let side = Double(picture.width)
        let part = CGRect(x: source.x * side, y: source.y * side, width: source.size * side, height: source.size * side)
        guard let cut = picture.cropping(to: part.integral) else { return data }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).pngData { _ in
            UIImage(cgImage: cut).draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
        }
    }
}

/// Aynı kareyi bir kez indirir.
private actor RadarTiles {
    static let shared = RadarTiles()
    private var running: [URL: Task<Data, any Error>] = [:]
    private let session: URLSession = {
        let settings = URLSessionConfiguration.default
        settings.urlCache = URLCache(memoryCapacity: 20_000_000, diskCapacity: 60_000_000)
        settings.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: settings)
    }()

    /// Kareler alınamazsa yağış yok denmez.
    static func isDry(_ frame: WeatherRadar.Frame, latitude: Double, longitude: Double) async -> Bool? {
        let tiles = WeatherRadar.Tile.around(latitude: latitude, longitude: longitude)
        for tile in tiles {
            guard let url = frame.url(tile), let data = try? await shared.data(from: url), let isEmpty = isEmpty(data) else { return nil }
            if !isEmpty { return false }
        }
        return tiles.isEmpty ? nil : true
    }

    /// Küçültülmüş karede tek bir renkli nokta bile yağıştır.
    private static func isEmpty(_ data: Data) -> Bool? {
        guard let picture = UIImage(data: data)?.cgImage else { return nil }
        let side = 128
        var alpha = [UInt8](repeating: 0, count: side * side)
        let isDrawn = alpha.withUnsafeMutableBytes { space in
            guard let context = CGContext(
                data: space.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? alpha.allSatisfy { $0 < 24 } : nil
    }

    func data(from url: URL) async throws -> Data {
        if let task = running[url] { return try await task.value }
        let task = Task { [session] in
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
        running[url] = task
        defer { running[url] = nil }
        return try await task.value
    }
}
