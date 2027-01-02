import StreamCore
import CryptoKit
import Foundation
import UIKit

extension Backup {
    /// İçerik değişmediyse aynı kalır, boşuna yeniden yazılmaz.
    func digest() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Data(SHA256.hash(data: try encoder.encode(self)))
    }
}

/// Seçilen yedek dosyasını, içerik değiştikçe uygulamadan çıkarken yeniler.
@MainActor
@Observable
final class AutoBackup {
    private static let bookmarkKey = "otomatikYedekYeri"
    private static let dateKey = "otomatikYedekTarihi"
    private static let digestKey = "otomatikYedekOzeti"
    private static let failedKey = "otomatikYedekSorunu"
    private static let passwordID = UUID(uuidString: "6F6C6379-0000-4000-8000-796564656B00")!

    /// Seçilen dosyanın adı. Kapalıyken `nil`.
    private(set) var fileName: String?
    private(set) var lastDate: Date?
    private(set) var hasFailed: Bool
    @ObservationIgnored private let secrets: DeviceSecretStore
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var isRunning = false

    init(secrets: DeviceSecretStore) {
        self.secrets = secrets
        lastDate = defaults.object(forKey: Self.dateKey) as? Date
        hasFailed = defaults.bool(forKey: Self.failedKey)
        fileName = defaults.data(forKey: Self.bookmarkKey).map { data in
            var isStale = false
            let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
            return url?.lastPathComponent ?? tr("Yedek dosyası")
        }
    }

    /// Bu yerin dosyayı sonradan yenilemeye izin verip vermediğini hemen dener.
    func turnOn(file: URL, password: String, model: AppModel) async {
        do {
            let hasAccess = file.startAccessingSecurityScopedResource()
            defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
            defaults.set(try file.bookmarkData(), forKey: Self.bookmarkKey)
            try secrets.saveText(password, for: Self.passwordID)
        } catch {
            turnOff()
            hasFailed = true
            return
        }
        fileName = file.lastPathComponent
        defaults.removeObject(forKey: Self.digestKey)
        await run(model)
        if hasFailed {
            turnOff()
            hasFailed = true
        }
    }

    func turnOff() {
        for key in [Self.bookmarkKey, Self.dateKey, Self.digestKey, Self.failedKey] { defaults.removeObject(forKey: key) }
        secrets.delete(id: Self.passwordID)
        fileName = nil
        lastDate = nil
        hasFailed = false
    }

    /// Uygulama arka plana geçerken çağrılır. iOS'tan bitirmek için ek süre ister.
    func runInBackground(_ model: AppModel) {
        guard fileName != nil else { return }
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await run(model)
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private func run(_ model: AppModel) async {
        guard !isRunning, let bookmark = defaults.data(forKey: Self.bookmarkKey) else { return }
        isRunning = true
        defer { isRunning = false }
        do {
            guard let password = try secrets.text(for: Self.passwordID) else { throw StorageError() }
            let backup = try model.makeBackup()
            let digest = try backup.digest()
            guard digest != defaults.data(forKey: Self.digestKey) else { return }
            let data = try await BackupCipher.seal(backup, password: password)
            if let renewed = try await Self.write(data, to: bookmark) {
                defaults.set(renewed, forKey: Self.bookmarkKey)
            }
            defaults.set(digest, forKey: Self.digestKey)
            defaults.set(Date.now, forKey: Self.dateKey)
            lastDate = .now
            hasFailed = false
        } catch {
            hasFailed = true
        }
        defaults.set(hasFailed, forKey: Self.failedKey)
    }

    /// Dosya taşındıysa yeni yer imini döndürür.
    @concurrent
    private static func write(_ data: Data, to bookmark: Data) async throws -> Data? {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var writeError: (any Error)?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do { try data.write(to: target) } catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
        return isStale ? try url.bookmarkData() : nil
    }
}
