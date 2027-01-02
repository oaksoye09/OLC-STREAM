import Foundation
import StreamCore
import UIKit

/// Yedeği kullanıcının kendi pCloud hesabına koyar. Dosya telefondan çıkmadan şifrelenir.
@MainActor
@Observable
final class PCloudBackup {
    static let shared = PCloudBackup()

    /// pCloud'daki uygulama kaydının herkese açık numarası, gizli değildir.
    private static let clientID = "OppMEsO3iVp"
    private static let emailKey = "pcloudMaili"
    private static let dateKey = "pcloudYedekTarihi"
    private static let digestKey = "pcloudYedekOzeti"
    private static let problemKey = "pcloudYedekSorunu"
    private static let sessionID = UUID(uuidString: "6F6C6379-0000-4000-8000-70636C6F7564")!
    private static let passwordID = UUID(uuidString: "6F6C6379-0000-4000-8000-70636C707764")!

    private(set) var isConnected = false
    private(set) var email: String?
    /// Yedek parolası belirlendi, uygulamadan çıktıkça yedek yenilenir.
    private(set) var isAutomatic = false
    private(set) var lastDate: Date?
    private(set) var files: [PCloudFile] = []
    /// Son otomatik yedeğin sorunu.
    private(set) var problem: String?

    @ObservationIgnored private var session: PCloudSession?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let secrets = DeviceSecretStore(files: .live)
    @ObservationIgnored private let client = PCloudClient(http: URLSessionFetcher())

    private init() {
        if let text = try? secrets.text(for: Self.sessionID) {
            session = try? JSONDecoder().decode(PCloudSession.self, from: Data(text.utf8))
        }
        isConnected = session != nil
        guard isConnected else { return }
        email = defaults.string(forKey: Self.emailKey)
        lastDate = defaults.object(forKey: Self.dateKey) as? Date
        problem = defaults.string(forKey: Self.problemKey)
        isAutomatic = (try? secrets.text(for: Self.passwordID)) != nil
    }

    var status: String {
        guard isConnected else { return tr("Bağlı değil") }
        return isAutomatic ? tr("Otomatik") : tr("Bağlı")
    }

    // MARK: Bağlanma

    static func page(state: String) -> URL? { PCloudClient.page(clientID: clientID, state: state) }

    func connect(with address: URL, state: String) async throws {
        let new = try PCloudClient.session(from: address, state: state)
        let found = try await client.email(new)
        try secrets.saveText(String(decoding: JSONEncoder().encode(new), as: UTF8.self), for: Self.sessionID)
        session = new
        isConnected = true
        email = found
        defaults.set(found, forKey: Self.emailKey)
        report(nil)
        try await refresh()
    }

    /// Telefondaki bağlantıyı siler. pCloud'daki yedekler kalır.
    func disconnect() {
        turnOff()
        secrets.delete(id: Self.sessionID)
        defaults.removeObject(forKey: Self.emailKey)
        session = nil
        isConnected = false
        email = nil
        files = []
    }

    // MARK: Yedek

    func turnOn(password: String, model: AppModel) async throws {
        try secrets.saveText(password, for: Self.passwordID)
        do {
            try await write(model, password: password)
            isAutomatic = true
            report(nil)
        } catch {
            secrets.delete(id: Self.passwordID)
            throw error
        }
        try await refresh()
    }

    func turnOff() {
        for key in [Self.dateKey, Self.digestKey] { defaults.removeObject(forKey: key) }
        secrets.delete(id: Self.passwordID)
        isAutomatic = false
        lastDate = nil
        report(nil)
    }

    func backUpNow(_ model: AppModel) async throws {
        guard let password = try secrets.text(for: Self.passwordID) else { throw StorageError() }
        try await write(model, password: password)
        report(nil)
        try await refresh()
    }

    /// Uygulama arka plana geçerken çağrılır. iOS'tan bitirmek için ek süre ister.
    func runInBackground(_ model: AppModel) {
        guard isAutomatic, !isRunning else { return }
        isRunning = true
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            do {
                try await writeIfChanged(model)
                report(nil)
            } catch SourceError.unreachable {
                // İnternet yokken sorun sayılmaz, bir sonraki çıkışta yeniden denenir.
            } catch is CancellationError {
            } catch {
                report(error.userMessage)
            }
            isRunning = false
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private func writeIfChanged(_ model: AppModel) async throws {
        let backup = try model.makeBackup()
        // Yeni kurulmuş boş uygulama, dolu yedeğin yerine geçmesin.
        guard !backup.entries.isEmpty || !backup.favorites.isEmpty else { return }
        guard try backup.digest() != defaults.data(forKey: Self.digestKey) else { return }
        guard let password = try secrets.text(for: Self.passwordID) else { throw StorageError() }
        try await write(model, password: password)
    }

    private func write(_ model: AppModel, password: String) async throws {
        guard let session else { throw PCloudError.signedOut }
        let backup = try model.makeBackup()
        let digest = try backup.digest()
        let data = try await BackupCipher.seal(backup, password: password)
        try await client.upload(data, name: CloudBackupName.name(for: .now), session)
        defaults.set(digest, forKey: Self.digestKey)
        defaults.set(Date.now, forKey: Self.dateKey)
        lastDate = .now
        // Eskiler silinemezse yedek yine de alınmıştır.
        let old = (try? await client.files(session)).map(CloudBackupName.expired) ?? []
        for file in old { try? await client.delete(file, session) }
    }

    private func report(_ text: String?) {
        problem = text
        defaults.set(text, forKey: Self.problemKey)
    }

    // MARK: Geri yükleme

    func refresh() async throws {
        guard let session else { return }
        files = try await client.files(session).filter { CloudBackupName.isBackup($0.name) }
    }

    func download(_ file: PCloudFile) async throws -> Data {
        guard let session else { throw PCloudError.signedOut }
        return try await client.download(file, session)
    }
}
