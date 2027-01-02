import CryptoKit
import Foundation
import StreamCore
import SwiftUI

/// İki tarafın en son aynı olduğu hâlin özeti. İçerik geri okunamasın diye özetler hesabın anahtarıyla alınır.
struct SyncBase: Codable, Equatable {
    let accounts: [String: String]
    let favorites: [String: String]
    let recents: [String: String]
    let settings: String
    /// Bütün içerik.
    let whole: String

    init(_ backup: Backup, key: SymmetricKey) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func digest(_ data: Data) -> String { Data(HMAC<SHA256>.authenticationCode(for: data, using: key)).base64EncodedString() }
        accounts = Dictionary(
            try backup.entries.map { ($0.source.id.uuidString, digest(try encoder.encode($0))) }, uniquingKeysWith: { first, _ in first })
        // Favorilerin yalnızca var olup olmadığına bakılır.
        favorites = Dictionary(backup.favorites.map { ($0.id, "") }, uniquingKeysWith: { first, _ in first })
        recents = Dictionary(backup.recents.map { ($0.id, "") }, uniquingKeysWith: { first, _ in first })
        settings = digest(backup.settings ?? Data())
        whole = digest(try encoder.encode(backup))
    }
}

/// Mail ile üyelik. Hesaplar, favoriler, izlenenler ve ayarlar aynı üyelikle açılan telefonlarda aynı kalır.
@MainActor
@Observable
final class AccountSync {
    static let shared = AccountSync()

    /// Üyelik sunucusu. Boşken üyelik hiçbir yerde görünmez.
    private static let address = ""
    private static let publishableKey = ""

    private static let emailKey = "uyelikMaili"
    private static let dateKey = "uyelikTarihi"
    private static let baseKey = "uyelikSonHali"
    private static let versionKey = "uyelikSurumu"
    private static let tokenID = UUID(uuidString: "6F6C6379-0000-4000-8000-757965746F6B")!
    private static let secretID = UUID(uuidString: "6F6C6379-0000-4000-8000-757965616E68")!

    /// Paroladan çıkan iki ayrı değer: biri sunucuya parola yerine gider, öbürü telefondan hiç çıkmaz.
    private struct Keys: Sendable {
        let login: String
        let content: SymmetricKey

        @concurrent
        static func derive(email: String, password: String) async throws -> Keys {
            let master = try BackupCipher.key(password: password, salt: Data("olc-uyelik:\(email)".utf8))
            func part(_ name: String) -> Data { Data(HMAC<SHA256>.authenticationCode(for: Data(name.utf8), using: master)) }
            // Sunucu büyük harf, küçük harf, rakam veya işaret isterse hepsi bulunsun.
            let login = "Olc1." + part("giris").map { String(format: "%02x", $0) }.joined()
            return Keys(login: login, content: SymmetricKey(data: part("icerik")))
        }
    }

    private(set) var email: String?
    private(set) var lastDate: Date?
    private(set) var isRunning = false
    /// Son eşitlemenin sorunu, ekranda gösterilecek hâliyle.
    private(set) var problem: String?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let secrets = DeviceSecretStore(files: .live)
    @ObservationIgnored private let service: AccountService?
    /// Kod beklenirken tutulur, diske yazılmaz.
    @ObservationIgnored private var pendingKeys: Keys?
    @ObservationIgnored private var lastTry = Date.distantPast

    var isAvailable: Bool { service != nil }

    private init() {
        service = URL(string: Self.address).flatMap { url in
            Self.publishableKey.isEmpty
                ? nil : AccountService(project: .init(url: url, key: Self.publishableKey), app: "olcstream", http: URLSessionFetcher())
        }
        email = defaults.string(forKey: Self.emailKey)
        lastDate = defaults.object(forKey: Self.dateKey) as? Date
    }

    static func cleaned(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "en_US"))
    }

    // MARK: - Üyelik

    func signUp(email: String, password: String) async throws {
        let keys = try await Keys.derive(email: email, password: password)
        try await service?.signUp(email: email, password: keys.login)
        pendingKeys = keys
    }

    func resendCode(email: String) async throws { try await service?.resendCode(email: email) }

    func confirm(code: String, email: String) async throws {
        guard let service, let keys = pendingKeys else { throw AccountError.signedOut }
        try begin(await service.verify(code: code, email: email, kind: .signUp), email: email, key: keys.content)
    }

    func signIn(email: String, password: String) async throws {
        guard let service else { return }
        let keys = try await Keys.derive(email: email, password: password)
        try begin(await service.signIn(email: email, password: keys.login), email: email, key: keys.content)
    }

    func requestRecovery(email: String) async throws { try await service?.requestRecovery(email: email) }

    /// Eski parolayla şifrelenmiş içerik artık açılamaz, sunucudan silinir ve yerine bu telefondaki konur.
    func recover(code: String, email: String, newPassword: String) async throws {
        guard let service else { return }
        let keys = try await Keys.derive(email: email, password: newPassword)
        let session = try await service.verify(code: code, email: email, kind: .recovery)
        try await service.setPassword(keys.login, session)
        try begin(session, email: email, key: keys.content)
        replacesContent = true
    }

    @ObservationIgnored private var replacesContent = false

    private func begin(_ session: AccountService.Session, email: String, key: SymmetricKey) throws {
        try secrets.saveText(session.refreshToken, for: Self.tokenID)
        try secrets.saveText(key.withUnsafeBytes { Data($0) }.base64EncodedString(), for: Self.secretID)
        for name in [Self.baseKey, Self.versionKey, Self.dateKey] { defaults.removeObject(forKey: name) }
        defaults.set(email, forKey: Self.emailKey)
        self.email = email
        lastDate = nil
        problem = nil
        pendingKeys = nil
        replacesContent = false
    }

    /// Telefondaki hesaplar ve favoriler kalır, yalnızca eşitleme durur.
    func signOut() {
        for name in [Self.emailKey, Self.baseKey, Self.versionKey, Self.dateKey] { defaults.removeObject(forKey: name) }
        secrets.delete(id: Self.tokenID)
        secrets.delete(id: Self.secretID)
        email = nil
        lastDate = nil
        problem = nil
    }

    func deleteAccount() async throws {
        guard let service else { return }
        try await service.deleteAccount(renewed(service))
        signOut()
    }

    // MARK: - Eşitleme

    private func renewed(_ service: AccountService) async throws -> AccountService.Session {
        guard let token = try secrets.text(for: Self.tokenID) else { throw AccountError.signedOut }
        let session = try await service.renew(token)
        try secrets.saveText(session.refreshToken, for: Self.tokenID)
        return session
    }

    /// Uygulamaya her dönüşte çağrılır, dakikada birden sık denenmez.
    func syncIfDue(_ model: AppModel, changed: () -> Void) async {
        guard lastTry.timeIntervalSinceNow < -60 else { return }
        await sync(model, changed: changed)
    }

    /// - Parameter changed: Başka telefondan gelenler bu telefona işlendiğinde çağrılır.
    func sync(_ model: AppModel, changed: () -> Void) async {
        guard let service, let owner = email, !isRunning else { return }
        isRunning = true
        lastTry = .now
        defer { isRunning = false }
        do {
            guard let text = try secrets.text(for: Self.secretID), let data = Data(base64Encoded: text) else { throw AccountError.signedOut }
            let key = SymmetricKey(data: data)
            let session = try await renewed(service)
            // Aynı anda başka telefon yazarsa onunki alınıp yeniden denenir.
            for _ in 0..<4 {
                guard email == owner else { return }
                if try await exchange(model, service, session, key, owner: owner, changed: changed) { break }
            }
            guard email == owner else { return }
            lastDate = .now
            defaults.set(lastDate, forKey: Self.dateKey)
            problem = nil
        } catch is CancellationError {
        } catch BackupError.wrongPassword {
            problem = tr("Parola başka bir telefonda değişmiş. Çıkış yapıp yeni parolanla gir.")
        } catch {
            problem = error.userMessage
        }
    }

    /// Bu arada başka telefon yazdıysa `false`.
    private func exchange(
        _ model: AppModel, _ service: AccountService, _ session: AccountService.Session, _ key: SymmetricKey, owner: String,
        changed: () -> Void
    ) async throws -> Bool {
        var version = try await service.version(session)
        var base = defaults.data(forKey: Self.baseKey).flatMap { try? JSONDecoder().decode(SyncBase.self, from: $0) }
        if version != nil, version != defaults.string(forKey: Self.versionKey), !replacesContent {
            guard let content = try await service.content(session), let data = Data(base64Encoded: content.icerik) else {
                throw SourceError.unexpectedResponse
            }
            let remote = try await BackupCipher.open(data, key: key)
            guard email == owner else { return true }
            try model.merge(remote, base: base, key: key)
            changed()
            version = content.tarih
            base = try SyncBase(remote, key: key)
            try keep(base, version: content.tarih)
        }
        let backup = try model.makeBackup()
        let current = try SyncBase(backup, key: key)
        guard version == nil || replacesContent || current.whole != base?.whole else { return true }
        let sealed = try await BackupCipher.seal(backup, key: key).base64EncodedString()
        guard email == owner else { return true }
        guard let saved = try await service.save(sealed, replacing: version, session) else { return false }
        guard email == owner else { return true }
        replacesContent = false
        try keep(current, version: saved)
        return true
    }

    private func keep(_ base: SyncBase?, version: String) throws {
        defaults.set(try JSONEncoder().encode(base), forKey: Self.baseKey)
        defaults.set(version, forKey: Self.versionKey)
    }
}

/// Uygulamaya dönünce başka telefondakileri alır, çıkarken buradakileri gönderir.
struct AccountSyncing: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(WeatherModel.self) private var weather
    @Environment(Notifier.self) private var notifier
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            guard AccountSync.shared.email != nil else { return }
            switch phase {
            case .active: Task { await AccountSync.shared.syncIfDue(model, changed: reload) }
            case .background:
                let task = UIApplication.shared.beginBackgroundTask()
                Task {
                    await AccountSync.shared.sync(model, changed: reload)
                    UIApplication.shared.endBackgroundTask(task)
                }
            default: break
            }
        }
    }

    private func reload() {
        radio.reloadFavorites()
        weather.reloadPlace()
        Task { await notifier.reload() }
    }
}
