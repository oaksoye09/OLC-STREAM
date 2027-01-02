import StreamCore
import SwiftUI

/// Yol idaresinin kendi adresinden verdiği kameralar.
struct TrafficCameraList: View {
    let region: CameraRegion
    @State private var cameras: [TrafficCamera]?
    @State private var failure: String?
    @State private var query = ""
    /// Sınanan kameralar: açık olan `true`, görüntü vermeyen `false`.
    @State private var checked: [TrafficCamera.ID: Bool] = [:]
    private let http = URLSessionFetcher()

    private var shown: [TrafficCamera] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let open = (cameras ?? []).filter { checked[$0.id] != false }
        guard !words.isEmpty else { return open }
        return open.filter { $0.name.localizedStandardContains(words) || $0.place.localizedStandardContains(words) }
    }

    var body: some View {
        List(shown) { camera in
            Group {
                if let stream = camera.stream {
                    NavigationLink(value: PlayRequest(title: camera.name, video: .direct(stream), camera: camera)) { label(camera) }
                } else {
                    NavigationLink(value: camera) { label(camera) }
                }
            }
            // Satır görününce yayını sınar, görüntü vermeyen kamera listeden çıkar.
            .task(id: camera.id) {
                guard checked[camera.id] == nil else { return }
                let isOnAir = await camera.isOnAir(http: http)
                guard !Task.isCancelled else { return }
                withAnimation { checked[camera.id] = isOnAir }
            }
        }
        .listStyle(.insetGrouped)
        .topSearch(text: $query, prompt: tr("Semt veya yol ara"))
        .overlay {
            if let failure {
                ContentUnavailableView {
                    Label(tr("Kameralar alınamadı"), systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure)
                } actions: {
                    Button(tr("Yeniden dene")) { self.failure = nil }.mainButton()
                }
            } else if cameras == nil {
                ProgressView(tr("Yükleniyor"))
            } else if shown.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView(tr("Şu an açık kamera yok"), systemImage: "video.slash")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .task(id: failure == nil) {
            guard failure == nil else { return }
            if cameras == nil { cameras = await CameraLists.shared.known(region) }
            do {
                let latest = try await CameraLists.shared.latest(region)
                if latest != cameras { cameras = latest }
            } catch {
                if !Task.isCancelled, cameras == nil { failure = error.userMessage }
            }
        }
        .navigationTitle(region.shownValue)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func label(_ camera: TrafficCamera) -> some View {
        HStack(spacing: 12) {
            if let picture = camera.picture {
                WebPicture(url: picture).frame(width: 112).clipShape(.rect(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(camera.name).lineLimit(2)
                if !camera.place.isEmpty { Text(camera.place).font(.caption).foregroundStyle(.secondary) }
            }
            if checked[camera.id] == nil {
                Spacer(minLength: 0)
                ProgressView()
            }
        }
    }
}

/// Yalnızca fotoğraf veren kamera. Ekranda kaldığı sürece fotoğraf yenilenir.
struct CameraPhoto: View {
    let camera: TrafficCamera
    private static let interval = 20.0

    @State private var photo: UIImage?
    @State private var loadedAt: Date?
    @State private var hasFailed = false

    var body: some View {
        VStack(spacing: 12) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
            } else if hasFailed {
                ContentUnavailableView(tr("Görüntü alınamadı"), systemImage: "wifi.exclamationmark")
            } else {
                ProgressView(tr("Yükleniyor"))
            }
            if let loadedAt {
                Text(tr("Son alınan: \(loadedAt.formatted(.dateTime.hour().minute().second().locale(AppLanguage.locale)))"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(camera.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    private func load() async {
        guard let address = camera.picture else { return }
        let request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let data = try? await PictureCache.unsaved.data(for: request).0
        guard !Task.isCancelled else { return }
        guard let image = data.flatMap(UIImage.init(data:)) else {
            hasFailed = true
            return
        }
        photo = image
        loadedAt = .now
    }
}
