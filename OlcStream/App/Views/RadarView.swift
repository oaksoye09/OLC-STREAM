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
    /// Son karede yakında yağış yok. Boş harita bozuk sanılmasın diye yazılır.
    @State private var isDry = false

    var body: some View {
        RadarMap(latitude: latitude, longitude: longitude, frames: frames, index: index)
            .ignoresSafeArea(edges: .horizontal)
            .overlay {
                if failed {
                    ContentUnavailableView {
                        Label("Radar alınamadı", systemImage: "cloud.rain")
                    } actions: {
                        Button("Yeniden dene") { Task { await load() } }
                    }
                    .background(.regularMaterial)
                }
            }
            .overlay(alignment: .top) {
                if isDry {
                    Label("Şu an yakınında yağış yok", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: .capsule)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                }
            }
            .safeAreaInset(edge: .bottom) { if !frames.isEmpty { controls } }
            .navigationTitle("Hava radarı")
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

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Button(isPlaying ? "Durdur" : "Oynat", systemImage: isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }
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
                    Text("Radar saati")
                }
                if frames.indices.contains(index) {
                    Text(frames[index].date, format: .dateTime.hour().minute()).font(.headline.monospacedDigit())
                }
            }
            HStack {
                Text("Mavi hafif, sarı ve kırmızı kuvvetli yağış.")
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
    static func isDry(_ frame: WeatherRadar.Frame, latitude: Double, longitude: Double) async -> Bool {
        let tiles = WeatherRadar.Tile.around(latitude: latitude, longitude: longitude)
        for tile in tiles {
            guard let url = frame.url(tile), let data = try? await shared.data(from: url), isEmpty(data) else { return false }
        }
        return !tiles.isEmpty
    }

    /// Küçültülmüş karede tek bir renkli nokta bile yağıştır.
    private static func isEmpty(_ data: Data) -> Bool {
        guard let picture = UIImage(data: data)?.cgImage else { return false }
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
        return isDrawn && alpha.allSatisfy { $0 < 24 }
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
