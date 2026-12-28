import StreamCore
import SwiftUI

/// Yol idarelerinin kendi adresinden verdiği kameralar, bölge bölge.
struct CameraRegions: View {
    var body: some View {
        List {
            Section {
                ForEach(CameraRegion.allCases) { region in NavigationLink(region.rawValue, value: region) }
            } footer: {
                Text("ABD kameraları kesintisizdir. Londra kameraları birkaç dakikada bir yenilenen kısa videolardır. Kaynak: Caltrans. Powered by TfL Open Data.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Yol kameraları")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TrafficCameraList: View {
    let region: CameraRegion
    @State private var cameras: [TrafficCamera]?
    @State private var failure: String?
    @State private var query = ""

    private var shown: [TrafficCamera] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard let cameras, !words.isEmpty else { return cameras ?? [] }
        return cameras.filter { $0.name.localizedStandardContains(words) || $0.place.localizedStandardContains(words) }
    }

    var body: some View {
        List(shown) { camera in
            NavigationLink(value: PlayRequest(title: camera.name, video: .direct(camera.stream))) {
                HStack(spacing: 12) {
                    WebPicture(url: camera.picture).frame(width: 112).clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(camera.name).lineLimit(2)
                        if !camera.place.isEmpty { Text(camera.place).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Semt veya yol ara")
        .overlay {
            if let failure {
                ContentUnavailableView {
                    Label("Kameralar alınamadı", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Yeniden dene") { self.failure = nil }.buttonStyle(.borderedProminent)
                }
            } else if cameras == nil {
                ProgressView("Yükleniyor")
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .task(id: failure == nil) {
            guard failure == nil, cameras == nil else { return }
            do {
                cameras = try await region.cameras(http: URLSessionFetcher())
            } catch {
                if !Task.isCancelled { failure = error.userMessage }
            }
        }
        .navigationTitle(region.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}
