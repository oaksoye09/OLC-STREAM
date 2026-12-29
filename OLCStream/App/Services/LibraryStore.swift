import Foundation
import StreamCore

struct SavedLibrary: Codable {
    var sources: [Source] = []
    var favorites: [MediaItem] = []
    /// Son izlenen kanallar, en yenisi başta.
    var recents: [MediaItem] = []
}

/// Radyo widget'ı bütün kanal listesi yüklenmeden başlayabilsin diye saklanan hesap radyosu. Yayın adresi yazılmaz.
struct SavedRadio: Codable {
    let item: MediaItem
    let category: String
}

/// Hesap adlarını, favorileri ve kanal listelerini saklar. M3U listelerindeki adreslerde parola
/// bulunabildiği için dosyalar telefon kilitliyken okunamaz ve yedeğe girmez.
struct LibraryStore: Sendable {
    let folder: URL

    static let live = LibraryStore(
        folder: URL.applicationSupportDirectory.appending(path: "OlcStream", directoryHint: .isDirectory))

    /// Henüz hiç kayıt yoksa `nil` döner.
    func load() -> SavedLibrary? {
        guard let data = try? Data(contentsOf: libraryFile) else { return nil }
        return try? JSONDecoder().decode(SavedLibrary.self, from: data)
    }

    func save(_ library: SavedLibrary) throws {
        try write(JSONEncoder().encode(library), to: libraryFile)
    }

    func loadProgress() -> WatchProgress? {
        guard let data = try? Data(contentsOf: progressFile) else { return nil }
        return try? JSONDecoder().decode(WatchProgress.self, from: data)
    }

    func saveProgress(_ progress: WatchProgress) throws {
        try write(JSONEncoder().encode(progress), to: progressFile)
    }

    func loadRadios() -> [SavedRadio] {
        guard let data = try? Data(contentsOf: radiosFile) else { return [] }
        return (try? JSONDecoder().decode([SavedRadio].self, from: data)) ?? []
    }

    func saveRadios(_ radios: [SavedRadio]) throws {
        try write(JSONEncoder().encode(radios), to: radiosFile)
    }

    func playlist(for id: UUID) throws -> Data {
        try Data(contentsOf: playlistFile(id))
    }

    func savePlaylist(_ data: Data, for id: UUID) throws {
        try write(data, to: playlistFile(id))
    }

    /// Bağlantıdan yenilenen listenin kopyasını günceller.
    func cachePlaylist(_ data: Data, for id: UUID) throws {
        let file = playlistFile(id)
        guard needsRewrite(file), (try? Data(contentsOf: file)) != data else { return }
        try write(data, to: file)
    }

    func cachedCatalog(_ kind: MediaKind, for id: UUID) throws -> Catalog {
        Catalog(try JSONDecoder().decode(Catalog.Snapshot.self, from: Data(contentsOf: cacheFile(kind, id))))
    }

    func cache(_ catalog: Catalog, _ kind: MediaKind, for id: UUID) throws {
        let file = cacheFile(kind, id)
        guard needsRewrite(file) else { return }
        try write(JSONEncoder().encode(catalog.snapshot), to: file)
    }

    /// Kopya yalnızca açılışta liste sunucudan gelene kadar gösterilir. Büyük listelerin her yenilemede
    /// baştan yazılması telefonu yorduğu için birkaç saatlik kopya yerinde bırakılır.
    private func needsRewrite(_ file: URL) -> Bool {
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        return date.map { $0.timeIntervalSinceNow < -12 * 60 * 60 } ?? true
    }

    func secretFile(for id: UUID) throws -> Data? {
        let file = secretFileURL(id)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try Data(contentsOf: file)
    }

    func saveSecretFile(_ data: Data, for id: UUID) throws {
        try write(data, to: secretFileURL(id))
    }

    /// Hesaba ait liste, önbellek ve gizli bilgi dosyalarını siler.
    func deleteFiles(for id: UUID) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(id.uuidString) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private var libraryFile: URL { folder.appending(path: "kitaplik.json") }
    private var radiosFile: URL { folder.appending(path: "radyolar.json") }
    private var progressFile: URL { folder.appending(path: "izleme.json") }

    private func playlistFile(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).m3u")
    }

    private func cacheFile(_ kind: MediaKind, _ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString)-\(kind.rawValue).json")
    }

    private func secretFileURL(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString)-hesap")
    }

    private func write(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }
}
