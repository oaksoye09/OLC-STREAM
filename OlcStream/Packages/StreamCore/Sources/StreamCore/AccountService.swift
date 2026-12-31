import Foundation

public enum AccountError: Error, Equatable, Sendable {
    case wrongLogin
    case codeRejected
    case notAccepted
    case tooMany
    case signedOut
}

/// Üyelik sunucusu (Supabase). Yalnızca şifrelenmiş içerik gönderilir, parolanın kendisi hiç gönderilmez.
public struct AccountService: Sendable {
    public struct Project: Sendable {
        public let url: URL
        /// Uygulamalara konmak için verilen, gizli olmayan anahtar.
        public let key: String

        public init(url: URL, key: String) {
            self.url = url
            self.key = key
        }
    }

    public struct Session: Decodable, Sendable {
        public let accessToken: String
        /// Her yenilemede değişir, yenisi saklanmalıdır.
        public let refreshToken: String

        private enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
        }
    }

    public enum CodeKind: String, Sendable {
        case signUp = "email"
        case recovery
    }

    /// Sunucudaki içerik ve sürümü. Sürüm, sunucunun verdiği tarihin kendisidir.
    public struct Content: Decodable, Sendable {
        public let icerik: String
        public let tarih: String
    }

    private struct Version: Decodable {
        let tarih: String
    }

    private let project: Project
    private let app: String
    private let http: any HTTPFetching

    /// - Parameter app: Aynı hesap bütün uygulamalarda kullanılır, her birinin içeriği ayrı durur.
    public init(project: Project, app: String, http: any HTTPFetching) {
        self.project = project
        self.app = app
        self.http = http
    }

    // MARK: - Üyelik

    /// Maile kod gönderir. Kayıtlı bir mailde de aynı yanıt gelir, kimlerin üye olduğu anlaşılmasın diye.
    public func signUp(email: String, password: String) async throws {
        _ = try await send("auth/v1/signup", body: ["email": email, "password": password], refused: .notAccepted)
    }

    public func resendCode(email: String) async throws {
        _ = try await send("auth/v1/resend", body: ["type": "signup", "email": email], refused: .notAccepted)
    }

    public func requestRecovery(email: String) async throws {
        _ = try await send("auth/v1/recover", body: ["email": email], refused: .notAccepted)
    }

    public func verify(code: String, email: String, kind: CodeKind) async throws -> Session {
        try session(await send("auth/v1/verify", body: ["type": kind.rawValue, "email": email, "token": code], refused: .codeRejected))
    }

    public func signIn(email: String, password: String) async throws -> Session {
        try session(await send("auth/v1/token?grant_type=password", body: ["email": email, "password": password], refused: .wrongLogin))
    }

    public func renew(_ refreshToken: String) async throws -> Session {
        try session(await send("auth/v1/token?grant_type=refresh_token", body: ["refresh_token": refreshToken], refused: .signedOut))
    }

    public func setPassword(_ password: String, _ session: Session) async throws {
        _ = try await send("auth/v1/user", method: "PUT", body: ["password": password], session, refused: .notAccepted)
    }

    public func deleteAccount(_ session: Session) async throws {
        _ = try await send("rest/v1/rpc/hesabimi_sil", body: [:], session, refused: .signedOut)
    }

    // MARK: - İçerik

    /// Henüz bir şey gönderilmediyse `nil`.
    public func version(_ session: Session) async throws -> String? {
        let data = try await send("rest/v1/yedek?select=tarih&uygulama=eq.\(app)", method: "GET", session, refused: .signedOut)
        return try decode([Version].self, data).first?.tarih
    }

    public func content(_ session: Session) async throws -> Content? {
        let data = try await send("rest/v1/yedek?select=icerik,tarih&uygulama=eq.\(app)", method: "GET", session, refused: .signedOut)
        return try decode([Content].self, data).first
    }

    /// İçeriği yalnızca sunucudaki hâlâ `version` ise değiştirir ve yeni sürümü döndürür.
    /// Bu arada başka bir telefon yazdıysa `nil` döner, böylece onun yazdığı ezilmez.
    public func save(_ content: String, replacing version: String?, _ session: Session, now: Date = .now) async throws -> String? {
        let date = now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        let headers = ["Prefer": "return=representation"]
        do {
            let data: Data
            if let version {
                data = try await send(
                    "rest/v1/yedek?select=tarih&uygulama=eq.\(app)&tarih=eq.\(Self.escaped(version))", method: "PATCH",
                    body: ["icerik": content, "tarih": date], session, headers: headers, refused: nil)
            } else {
                data = try await send(
                    "rest/v1/yedek?select=tarih", body: ["uygulama": app, "icerik": content, "tarih": date], session,
                    headers: headers, refused: nil)
            }
            return try decode([Version].self, data).first?.tarih
        } catch SourceError.httpStatus(409) {
            return nil
        }
    }

    // MARK: - İstek

    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
    }

    private func send(
        _ path: String, method: String = "POST", body: [String: String]? = nil, _ session: Session? = nil,
        headers: [String: String] = [:], refused: AccountError?
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: project.url.appendingPathComponent("/"))?.absoluteURL else {
            throw SourceError.invalidAddress
        }
        var headers = headers
        headers["apikey"] = project.key
        headers["Content-Type"] = "application/json"
        if let session { headers["Authorization"] = "Bearer \(session.accessToken)" }
        do {
            return try await http.data(for: HTTPRequest(
                url: url, method: method, headers: headers, body: try body.map { try JSONEncoder().encode($0) }))
        } catch SourceError.httpStatus(429) {
            throw AccountError.tooMany
        } catch SourceError.invalidCredentials {
            throw refused ?? AccountError.signedOut
        } catch SourceError.httpStatus(let status) where (400..<500).contains(status) {
            throw refused ?? SourceError.httpStatus(status)
        }
    }

    private func session(_ data: Data) throws -> Session { try decode(Session.self, data) }

    private func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        guard let value = try? JSONDecoder().decode(type, from: data) else { throw SourceError.unexpectedResponse }
        return value
    }
}

/// İki telefonun listeleri birleştirilirken bu telefonda yapılacaklar. Değerler içeriğin özetidir.
public struct SyncChanges: Equatable, Sendable {
    public let added: Set<String>
    public let removed: Set<String>
    public let updated: Set<String>

    /// `base` yoksa (ilk eşitleme) hiçbir şey silinmez, iki taraf toplanır.
    public init(local: [String: String], remote: [String: String], base: [String: String]?) {
        let old = base ?? [:]
        added = Set(remote.keys.filter { local[$0] == nil && (old[$0] == nil || old[$0] != remote[$0]) })
        removed = Set(local.keys.filter { remote[$0] == nil && old[$0] != nil && old[$0] == local[$0] })
        // İki tarafta da değiştiyse buradaki kalır.
        updated = Set(remote.keys.filter { local[$0] != nil && local[$0] != remote[$0] && old[$0] == local[$0] })
    }
}
