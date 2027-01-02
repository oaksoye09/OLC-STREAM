import Foundation
import Observation
import StreamCore

/// Kullanıcının kendi yayın akışı adresleri (XMLTV). Hesabın akış vermediği kanallarda sırayla bakılır.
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

    /// Adreste kullanıcı adı ve parola bulunabildiği için gizli bilgilerle birlikte saklanır, her satırda bir adres.
    private static let addressID = UUID(uuidString: "9D3C7A10-52E4-4B0C-8F6D-7E1B0A2C4D55")!
    private static let dateKey = "yayinAkisiTarihi"

    /// Üstteki adres önce kullanılır.
    private(set) var addresses: [String] = []
    /// Adreslerin verdiği kanal sayısı ve sorunları.
    private(set) var channelCounts: [String: Int] = [:]
    private(set) var failures: [String: String] = [:]
    private(set) var isLoading = false

    @ObservationIgnored private var guides: [String: ProgrammeGuide] = [:]
    @ObservationIgnored private var hasRead = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var lastFailure: Date?
    @ObservationIgnored private let secrets = DeviceSecretStore(files: .live)
    @ObservationIgnored private let http = URLSessionFetcher()

    private static let file = URL.cachesDirectory.appending(path: "yayin-akislari.json")

    private init() {
        let text = (try? DeviceSecretStore(files: .live).text(for: Self.addressID)) ?? ""
        addresses = text.split(separator: "\n").map(String.init)
    }

    var lastUpdate: Date? { UserDefaults.standard.object(forKey: Self.dateKey) as? Date }

    /// Adresi listenin sonuna ekler ve hemen indirir. Adres uygun değilse nedenini döner.
    func add(_ text: String) async -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else {
            return tr("Adres http veya https ile başlamalı.")
        }
        guard !addresses.contains(text) else { return tr("Bu adres zaten ekli.") }
        addresses.append(text)
        let isSaved = save()
        await refresh()
        return isSaved ? nil : tr("Adres kaydedilemedi, uygulama kapanınca silinir.")
    }

    func remove(at offsets: IndexSet) {
        for address in offsets.map({ addresses[$0] }) {
            guides[address] = nil
            channelCounts[address] = nil
            failures[address] = nil
        }
        addresses = addresses.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        save()
    }

    func moveUp(_ address: String) {
        guard let index = addresses.firstIndex(of: address), index > 0 else { return }
        addresses.swapAt(index, index - 1)
        save()
    }

    @discardableResult
    private func save() -> Bool {
        guard !addresses.isEmpty else {
            secrets.delete(id: Self.addressID)
            UserDefaults.standard.removeObject(forKey: Self.dateKey)
            try? FileManager.default.removeItem(at: Self.file)
            return true
        }
        return (try? secrets.saveText(addresses.joined(separator: "\n"), for: Self.addressID)) != nil
    }

    func refresh() async {
        // Süren indirme yeni eklenen adresi bilmeyebilir, bitince bir kez daha bakılır.
        if let loading { await loading.value }
        guard !addresses.isEmpty, loading == nil else { return }
        let task = Task {
            await downloadAll()
            loading = nil
        }
        loading = task
        await task.value
    }

    func programmes(for channel: String) async -> [Programme] {
        guard !addresses.isEmpty else { return [] }
        if !hasRead, lastUpdate != nil { await readSaved() }
        let isOld = lastUpdate.map { $0.timeIntervalSinceNow < -Self.maximumAge } ?? true
        // Yanıt vermeyen adres her kanalda yeniden denenmez.
        if isOld, (lastFailure?.timeIntervalSinceNow ?? -.infinity) < -10 * 60 {
            // Eldeki akış varken kanal yenisini beklemez.
            if guides.isEmpty { await refresh() } else { Task { await refresh() } }
        }
        for address in addresses {
            if let found = guides[address]?.programmes(for: channel), !found.isEmpty { return found }
        }
        return []
    }

    private func readSaved() async {
        hasRead = true
        let file = Self.file
        let saved = await Task.detached {
            try? JSONDecoder().decode([String: ProgrammeGuide].self, from: Data(contentsOf: file))
        }.value
        guard guides.isEmpty else { return }
        guard let saved else {
            // Telefon önbelleği temizlemişse yeniden indirilir.
            UserDefaults.standard.removeObject(forKey: Self.dateKey)
            return
        }
        // Dosyada adresin kendisi değil sırası yazar.
        for (index, address) in addresses.enumerated() {
            guard let guide = saved[String(index)] else { continue }
            guides[address] = guide
            channelCounts[address] = guide.channelCount
        }
    }

    private func downloadAll() async {
        isLoading = true
        defer { isLoading = false }
        hasRead = true
        var isAnyLoaded = false
        for address in addresses {
            guard let url = URL(string: address) else { continue }
            do {
                let guide = try await Self.download(url, http: http)
                // İndirilirken silinmiş olabilir.
                guard addresses.contains(address) else { continue }
                guides[address] = guide
                channelCounts[address] = guide.channelCount
                failures[address] = nil
                isAnyLoaded = true
            } catch {
                failures[address] = tr("Yayın akışı alınamadı. \(error.userMessage)")
            }
        }
        guard isAnyLoaded else {
            lastFailure = .now
            return
        }
        lastFailure = nil
        UserDefaults.standard.set(Date.now, forKey: Self.dateKey)
        var saved: [String: ProgrammeGuide] = [:]
        for (index, address) in addresses.enumerated() { saved[String(index)] = guides[address] }
        await Self.write(saved, to: Self.file)
    }

    @concurrent
    private nonisolated static func download(_ url: URL, http: URLSessionFetcher) async throws -> ProgrammeGuide {
        var xml = try await http.data(for: HTTPRequest(url: url))
        if let body = xml.gzipBody { xml = try (body as NSData).decompressed(using: .zlib) as Data }
        return try ProgrammeGuide(xmltv: xml, window: DateInterval(start: .now - 2 * 60 * 60, duration: 50 * 60 * 60))
    }

    @concurrent
    private nonisolated static func write(_ guides: [String: ProgrammeGuide], to file: URL) async {
        try? JSONEncoder().encode(guides).write(to: file, options: .atomic)
    }
}
