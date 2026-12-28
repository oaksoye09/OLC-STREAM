import Foundation
import Observation
import StreamCore

/// Kullanıcının kendi yayın akışı adresi (XMLTV). Hesabın akış vermediği kanallarda kullanılır.
@MainActor
@Observable
final class CustomGuide {
    static let shared = CustomGuide()
    static let hoursKey = "yayinAkisiYenileme"
    static let defaultHours = 12
    /// Yayın akışının yenilenme sıklığı, hesapların akışı için de geçerlidir. 0: her açılışta.
    static var hours: Int { UserDefaults.standard.object(forKey: hoursKey) as? Int ?? defaultHours }
    /// "Her açılışta" seçiliyken yenilemeyi uygulamanın öne gelişi başlatır, izlerken bir gün geçerlidir.
    static var maximumAge: TimeInterval { Double(hours == 0 ? 24 : hours) * 60 * 60 }

    /// Adreste kullanıcı adı ve parola bulunabildiği için gizli bilgilerle birlikte saklanır.
    private static let addressID = UUID(uuidString: "9D3C7A10-52E4-4B0C-8F6D-7E1B0A2C4D55")!
    private static let dateKey = "yayinAkisiTarihi"

    private(set) var address = ""
    private(set) var channelCount: Int?
    private(set) var failure: String?
    private(set) var isLoading = false

    @ObservationIgnored private var guide: ProgrammeGuide?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var lastFailure: Date?
    @ObservationIgnored private let secrets = DeviceSecretStore(files: .live)
    @ObservationIgnored private let http = URLSessionFetcher()

    private var file: URL { .cachesDirectory.appending(path: "yayin-akisi.json") }

    private init() {
        address = (try? DeviceSecretStore(files: .live).text(for: Self.addressID)) ?? ""
    }

    var lastUpdate: Date? { UserDefaults.standard.object(forKey: Self.dateKey) as? Date }

    /// Adresi değiştirir ve akışı hemen indirir. Boş adres akışı kaldırır.
    func use(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        loading?.cancel()
        loading = nil
        guide = nil
        channelCount = nil
        failure = nil
        lastFailure = nil
        UserDefaults.standard.removeObject(forKey: Self.dateKey)
        try? FileManager.default.removeItem(at: file)
        guard !text.isEmpty else {
            address = ""
            secrets.delete(id: Self.addressID)
            return
        }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else {
            failure = "Adres http veya https ile başlamalı."
            return
        }
        address = text
        do {
            try secrets.saveText(text, for: Self.addressID)
        } catch {
            failure = "Adres kaydedilemedi, uygulama kapanınca silinir."
        }
        await refresh()
    }

    func refresh() async {
        guard let url = URL(string: address), !address.isEmpty else { return }
        if loading == nil {
            loading = Task {
                await download(url)
                if !Task.isCancelled { loading = nil }
            }
        }
        await loading?.value
    }

    func programmes(for channel: String) async -> [Programme] {
        guard !address.isEmpty else { return [] }
        if guide == nil, lastUpdate != nil { await readSaved() }
        let isOld = lastUpdate.map { $0.timeIntervalSinceNow < -Self.maximumAge } ?? true
        // Yanıt vermeyen adres her kanalda yeniden denenmez.
        if isOld, (lastFailure?.timeIntervalSinceNow ?? -.infinity) < -10 * 60 {
            // Eldeki akış varken kanal yenisini beklemez.
            if guide == nil { await refresh() } else { Task { await refresh() } }
        }
        return guide?.programmes(for: channel) ?? []
    }

    private func readSaved() async {
        let file = file
        let saved = await Task.detached {
            try? JSONDecoder().decode(ProgrammeGuide.self, from: Data(contentsOf: file))
        }.value
        guard guide == nil else { return }
        guide = saved
        channelCount = saved?.channelCount
        // Telefon önbelleği temizlemişse yeniden indirilir.
        if saved == nil { UserDefaults.standard.removeObject(forKey: Self.dateKey) }
    }

    private func download(_ url: URL) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await http.data(for: HTTPRequest(url: url))
            let file = file
            let new = try await Task.detached {
                var xml = data
                if let body = data.gzipBody { xml = try (body as NSData).decompressed(using: .zlib) as Data }
                let guide = try ProgrammeGuide(
                    xmltv: xml, window: DateInterval(start: .now - 2 * 60 * 60, duration: 50 * 60 * 60))
                try? JSONEncoder().encode(guide).write(to: file, options: .atomic)
                return guide
            }.value
            guard !Task.isCancelled else { return }
            guide = new
            channelCount = new.channelCount
            failure = nil
            lastFailure = nil
            UserDefaults.standard.set(Date.now, forKey: Self.dateKey)
        } catch {
            guard !Task.isCancelled else { return }
            lastFailure = .now
            failure = "Yayın akışı alınamadı. \(error.userMessage)"
        }
    }
}
