import AVFoundation
import Observation
import VLCKit

/// Yayının televizyona gönderilmesi: AirPlay'i iPhone'un oynatıcısı, Chromecast'i VLC yapar.
@MainActor
@Observable
final class TVOutput {
    static let shared = TVOutput()

    /// Ses veya görüntü AirPlay ile başka cihazda.
    private(set) var isAirPlay = false
    /// Ev ağında bulunan Chromecast'li televizyonlar.
    private(set) var devices: [VLCRendererItem] = []
    /// Yayının gönderildiği Chromecast.
    private(set) var chosen: VLCRendererItem?
    @ObservationIgnored private var discoverer: VLCRendererDiscoverer?

    /// Yayın telefonda değil. Televizyon daha geç açılır, yavaş sayılıp başka kaynağa geçilmez.
    var isOn: Bool { isAirPlay || chosen != nil }

    private init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.updateRoute() }
        }
        updateRoute()
    }

    private func updateRoute() {
        let now = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        if now != isAirPlay { isAirPlay = now }
    }

    /// Seçim sayfası açıkken televizyonları arar.
    func search() async {
        if discoverer == nil {
            let names = (VLCRendererDiscoverer.list() ?? []).map(\.name)
            guard let name = names.first(where: { $0.localizedCaseInsensitiveContains("bonjour") }) ?? names.first else { return }
            discoverer = VLCRendererDiscoverer(name: name)
            _ = discoverer?.start()
        }
        while !Task.isCancelled {
            // İkinci bit: cihaz görüntü de oynatır. Yalnızca hoparlör olanlar alınmaz.
            devices = (discoverer?.renderers ?? []).filter { $0.flags.rawValue & 2 != 0 }
            try? await Task.sleep(for: .seconds(1))
        }
        // Yayın gönderilirken arama açık kalır, yoksa televizyon listeden düşer.
        guard chosen == nil else { return }
        discoverer?.stop()
        discoverer = nil
        devices = []
    }

    func choose(_ device: VLCRendererItem?) { chosen = device }
}
