import Foundation
import StreamCore

/// Trakt bağlantısı: izlenen film ve bölümleri bildirir, Trakt'ta izlenmiş olanları okur.
@MainActor
@Observable
final class TraktAccount {
    static let shared = TraktAccount()
    static let clientKey = "traktUygulamasi"
    static let reportsKey = "traktaBildir"
    static let readsKey = "trakttanOku"

    private static let tokenID = UUID(uuidString: "6F6C6379-0000-4000-8000-7472616B7400")!
    private static let waitingKey = "traktBekleyenler"
    /// Bu orandan sonra izlenmiş sayılır ve hemen bildirilir, uygulama kapatılsa da kaybolmaz.
    private static let finished = 90.0
    /// Trakt'ın kendi sınırı.
    private static let counted = 80.0

    private struct Session {
        let title: TraktTitle
        var percent: Double
    }

    private(set) var isConnected = false
    private(set) var code: TraktCode?
    private(set) var isStarting = false
    private(set) var problem: String?
    /// Bağlantı yokken biriken işaretler.
    private(set) var waiting: [TraktMark] = [] {
        didSet { defaults.set(try? JSONEncoder().encode(waiting), forKey: Self.waitingKey) }
    }

    @ObservationIgnored private var tokens: TraktTokens?
    @ObservationIgnored private var session: Session?
    /// Az önce izlendi sayılanlar, ekran yeniden açılınca ikinci kez bildirilmez.
    @ObservationIgnored private var recent: [TraktTitle: Date] = [:]
    @ObservationIgnored private var signIn: Task<Void, Never>?
    @ObservationIgnored private var refreshing: Task<TraktTokens, any Error>?
    /// İstekler sırayla gider: başladı bilgisi bitti bilgisinin arkasına düşmez.
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let secrets = DeviceSecretStore(files: .live)
    @ObservationIgnored private let http = URLSessionFetcher()

    private init() {
        if let text = try? secrets.text(for: Self.tokenID) {
            tokens = try? JSONDecoder().decode(TraktTokens.self, from: Data(text.utf8))
        }
        isConnected = tokens != nil
        if let data = defaults.data(forKey: Self.waitingKey) {
            waiting = (try? JSONDecoder().decode([TraktMark].self, from: data)) ?? []
        }
    }

    private var client: TraktClient {
        TraktClient(clientID: defaults.string(forKey: Self.clientKey) ?? "", http: http)
    }

    /// Trakt hesabı ilk profilindir, ötekilerin izledikleri ona yazılmaz.
    private var isOwner: Bool { Profiles.shared.activeID == Profile.mainID }
    private var reports: Bool { isConnected && isOwner && defaults.object(forKey: Self.reportsKey) as? Bool ?? true }
    private var reads: Bool { isConnected && isOwner && defaults.object(forKey: Self.readsKey) as? Bool ?? true }

    // MARK: Bağlanma

    func connect() {
        signIn?.cancel()
        problem = nil
        code = nil
        isStarting = true
        let client = self.client
        signIn = Task {
            do {
                let found = try await client.code()
                guard !Task.isCancelled else { return }
                code = found
                isStarting = false
                try await wait(for: found, client)
            } catch {
                guard !Task.isCancelled else { return }
                code = nil
                isStarting = false
                problem = Self.message(for: error)
            }
        }
    }

    func cancelSignIn() {
        signIn?.cancel()
        code = nil
        isStarting = false
    }

    /// Kod Trakt sayfasında onaylanana kadar sorar.
    private func wait(for code: TraktCode, _ client: TraktClient) async throws {
        while Date.now < code.expires {
            try await Task.sleep(for: .seconds(code.interval))
            let found: TraktTokens?
            do {
                found = try await client.tokens(for: code)
            } catch SourceError.unreachable {
                // Safari'ye geçince bağlantı kesilebilir, dönünce sürer.
                continue
            }
            try Task.checkCancellation()
            guard let found else { continue }
            keep(found)
            self.code = nil
            return
        }
        throw TraktError.codeExpired
    }

    func disconnect() {
        cancelSignIn()
        if let tokens {
            let client = self.client
            Task { try? await client.revoke(tokens) }
        }
        forget()
        waiting = []
        problem = nil
    }

    private func keep(_ new: TraktTokens) {
        tokens = new
        isConnected = true
        guard let data = try? JSONEncoder().encode(new) else { return }
        do {
            try secrets.saveText(String(decoding: data, as: UTF8.self), for: Self.tokenID)
        } catch {
            problem = tr("Bağlantı kaydedilemedi, uygulama kapanınca yeniden bağlanman gerekir.")
        }
    }

    private func forget() {
        tokens = nil
        session = nil
        isConnected = false
        secrets.delete(id: Self.tokenID)
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case TraktError.unknownApp: tr("Trakt bu Client ID'yi tanımadı. Eksiksiz kopyaladığından emin ol.")
        case TraktError.codeExpired: tr("Kodun süresi doldu. Yeniden bağlan.")
        case TraktError.denied: tr("Trakt'ta izin verilmedi.")
        default: error.userMessage
        }
    }

    // MARK: Bildirme

    /// Oynatıcı ilerledikçe çağrılır.
    func watching(_ title: TraktTitle?, position: Double, length: Double) {
        guard reports, let title, length > 0 else { return }
        if let date = recent[title], date.timeIntervalSinceNow > -60 * 60 { return }
        let percent = min(max(position / length * 100, 0), 100)
        if session?.title == title {
            session?.percent = percent
        } else {
            stopped()
            session = Session(title: title, percent: percent)
            enqueue { try await $0.report(.start, title, percent: percent, $1) }
        }
        if percent >= Self.finished { stopped() }
    }

    /// Oynatıcı kapanınca veya başka bölüme geçilince çağrılır.
    func stopped() {
        guard let ending = session else { return }
        session = nil
        guard ending.percent >= 1 else { return }
        let isWatched = ending.percent >= Self.counted
        if isWatched { recent[ending.title] = .now }
        let mark = isWatched ? TraktMark(title: ending.title, isWatched: true, date: .now) : nil
        enqueue(orKeep: mark) { try await $0.report(.stop, ending.title, percent: ending.percent, $1) }
    }

    /// Elle konan veya kaldırılan izlendi işareti.
    func mark(_ title: TraktTitle?, isWatched: Bool) {
        guard reports, let title else { return }
        if !isWatched { recent[title] = nil }
        let mark = TraktMark(title: title, isWatched: isWatched, date: .now)
        enqueue(orKeep: mark) { try await $0.send([mark], $1) }
    }

    /// Bağlantı yokken biriken işaretleri gönderir.
    func sendWaiting() {
        if isConnected, !waiting.isEmpty { enqueue { _, _ in } }
    }

    private func enqueue(
        orKeep mark: TraktMark? = nil, _ work: @escaping @Sendable (TraktClient, TraktTokens) async throws -> Void
    ) {
        let earlier = queue
        queue = Task {
            await earlier?.value
            do {
                let tokens = try await validTokens()
                if !waiting.isEmpty {
                    let sent = waiting
                    try await client.send(sent, tokens)
                    waiting.removeFirst(min(sent.count, waiting.count))
                }
                try await work(client, tokens)
            } catch {
                if let mark, isConnected, Self.canRetry(error) { waiting.append(mark) }
            }
        }
    }

    /// Trakt'ın tanımadığı bir yapım bekletilmez, yoksa ardındakiler de gitmez.
    private static func canRetry(_ error: any Error) -> Bool {
        switch error {
        case SourceError.httpStatus(let status): status == 429 || status >= 500
        case SourceError.unexpectedResponse: false
        default: true
        }
    }

    private func validTokens() async throws -> TraktTokens {
        guard let tokens else { throw SourceError.missingCredentials }
        guard tokens.needsRefresh() else { return tokens }
        // Yenileme anahtarı bir kez geçerlidir, aynı anda iki istek yapılmaz.
        if let refreshing { return try await refreshing.value }
        let client = self.client
        let task = Task { try await client.refreshed(tokens) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let new = try await task.value
            guard isConnected else { throw SourceError.missingCredentials }
            keep(new)
            return new
        } catch SourceError.httpStatus(400), SourceError.invalidCredentials {
            forget()
            problem = tr("Trakt bağlantısı sona erdi. Yeniden bağlan.")
            throw SourceError.missingCredentials
        }
    }

    // MARK: Okuma

    /// Filmin Trakt'ta izlendiği zaman. Bağlı değilse veya izlenmediyse `nil`.
    func lastWatch(ofMovie imdbID: String) async -> Date? {
        guard await canRead(imdbID), let tokens = try? await validTokens() else { return nil }
        return try? await client.lastWatch(ofMovie: imdbID, tokens)
    }

    /// Dizinin Trakt'ta izlenmiş bölümleri.
    func watchedEpisodes(of imdbID: String) async -> [WatchProgress.EpisodeMark: Date] {
        guard await canRead(imdbID), let tokens = try? await validTokens() else { return [:] }
        return (try? await client.watchedEpisodes(of: imdbID, tokens)) ?? [:]
    }

    /// Gönderilmemiş işaret varken okunmaz, yoksa elle kaldırılan işaret geri gelir.
    private func canRead(_ imdbID: String) async -> Bool {
        guard reads, imdbID.hasPrefix("tt") else { return false }
        sendWaiting()
        await queue?.value
        return waiting.isEmpty
    }
}
