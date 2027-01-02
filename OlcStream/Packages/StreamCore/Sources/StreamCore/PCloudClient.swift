import Foundation

/// pCloud oturumu. Hesap Avrupa'daysa istekler ayrı sunucuya gider.
public struct PCloudSession: Codable, Equatable, Sendable {
    public let token: String
    public let host: String
}

public struct PCloudFile: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let size: Int
    public let modified: Date?
}

public enum PCloudError: Error, Equatable, Sendable {
    /// Kullanıcı pCloud sayfasında izin vermedi.
    case denied
    /// İzin pCloud'dan kaldırılmış.
    case signedOut
    case full
    case refused(Int)
}

/// pCloud'da yalnızca uygulamanın kendi klasörüne yedek koyar ve oradan okur.
public struct PCloudClient: Sendable {
    /// pCloud'daki uygulama kaydında da bu adres yazar.
    public static let redirect = "olcstream://pcloud"
    private static let hosts = ["api.pcloud.com", "eapi.pcloud.com"]
    private static let folder = "/Olc Stream"

    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    // MARK: Bağlanma

    public static func page(clientID: String, state: String) -> URL? {
        var parts = URLComponents(string: "https://my.pcloud.com/oauth2/authorize")
        parts?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "response_type", value: "token"),
            URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "state", value: state),
        ]
        return parts?.url
    }

    /// pCloud'un geri döndüğü adresteki oturum. Başka bir isteğe ait cevap kabul edilmez.
    public static func session(from address: URL, state: String) throws -> PCloudSession {
        guard let parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { throw SourceError.unexpectedResponse }
        var fragment = URLComponents()
        fragment.percentEncodedQuery = parts.percentEncodedFragment
        let items = (fragment.queryItems ?? []) + (parts.queryItems ?? [])
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if value("error") != nil { throw PCloudError.denied }
        guard value("state") == state, let token = value("access_token"), !token.isEmpty else { throw SourceError.unexpectedResponse }
        let host = value("hostname") ?? (value("locationid") == "2" ? hosts[1] : hosts[0])
        guard hosts.contains(host) else { throw SourceError.unexpectedResponse }
        return PCloudSession(token: token, host: host)
    }

    public func email(_ session: PCloudSession) async throws -> String {
        struct Answer: Decodable { let email: String }
        let answer: Answer = try await call("userinfo", [:], session)
        return answer.email
    }

    // MARK: Dosyalar

    /// Klasördeki dosyalar, en yenisi başta.
    public func files(_ session: PCloudSession) async throws -> [PCloudFile] {
        let answer: FolderAnswer = try await call("listfolder", ["folderid": String(try await folderID(session))], session)
        return (answer.metadata.contents ?? []).compactMap { entry in
            guard !entry.isfolder, let id = entry.fileid else { return nil }
            return PCloudFile(id: id, name: entry.name, size: entry.size ?? 0, modified: entry.modified.flatMap(Self.date))
        }
        .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }

    /// Aynı adlı dosya varsa yenisi yerine geçer, pCloud eskisini önceki sürüm olarak tutar.
    public func upload(_ data: Data, name: String, _ session: PCloudSession) async throws {
        struct Answer: Decodable { let fileids: [Int] }
        let boundary = "olc-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in [("access_token", session.token), ("folderid", String(try await folderID(session))), ("nopartial", "1")] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let answer: Answer = try await send("uploadfile", type: "multipart/form-data; boundary=\(boundary)", body: body, session)
        guard !answer.fileids.isEmpty else { throw SourceError.unexpectedResponse }
    }

    public func download(_ file: PCloudFile, _ session: PCloudSession) async throws -> Data {
        struct Answer: Decodable {
            let hosts: [String]
            let path: String
        }
        let answer: Answer = try await call("getfilelink", ["fileid": String(file.id)], session)
        guard let host = answer.hosts.first(where: { $0.hasSuffix(".pcloud.com") }), let url = URL(string: "https://\(host)\(answer.path)") else {
            throw SourceError.unexpectedResponse
        }
        return try await http.data(from: url)
    }

    public func delete(_ file: PCloudFile, _ session: PCloudSession) async throws {
        struct Answer: Decodable {}
        let _: Answer = try await call("deletefile", ["fileid": String(file.id)], session)
    }

    // MARK: İstekler

    private struct Status: Decodable { let result: Int }

    private struct FolderAnswer: Decodable {
        struct Entry: Decodable {
            let name: String
            let isfolder: Bool
            let fileid: Int?
            let size: Int?
            let modified: String?
        }

        struct Folder: Decodable {
            let folderid: Int
            let contents: [Entry]?
        }

        let metadata: Folder
    }

    private func folderID(_ session: PCloudSession) async throws -> Int {
        let answer: FolderAnswer = try await call("createfolderifnotexists", ["path": Self.folder], session)
        return answer.metadata.folderid
    }

    /// Oturum anahtarı adrese yazılmaz, istek gövdesinde gider.
    private func call<Answer: Decodable>(_ method: String, _ values: [String: String], _ session: PCloudSession) async throws -> Answer {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = values.merging(["access_token": session.token]) { first, _ in first }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
        return try await send(method, type: "application/x-www-form-urlencoded", body: Data(body.utf8), session)
    }

    private func send<Answer: Decodable>(_ method: String, type: String, body: Data, _ session: PCloudSession) async throws -> Answer {
        guard let url = URL(string: "https://\(session.host)/\(method)") else { throw SourceError.invalidAddress }
        let data: Data
        do {
            data = try await http.data(for: HTTPRequest(url: url, method: "POST", headers: ["Content-Type": type], body: body))
        } catch SourceError.invalidCredentials {
            throw PCloudError.signedOut
        }
        guard let status = try? JSONDecoder().decode(Status.self, from: data) else { throw SourceError.unexpectedResponse }
        switch status.result {
        case 0: break
        case 1000, 2000, 2094, 2095: throw PCloudError.signedOut
        case 2008: throw PCloudError.full
        default: throw PCloudError.refused(status.result)
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SourceError.unexpectedResponse }
        return answer
    }

    /// Örnek: "Wed, 02 Oct 2013 14:29:11 +0000".
    private static func date(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return format.date(from: text)
    }
}

/// Buluttaki yedeklerin adları: her güne bir dosya, yalnızca son yedi gün kalır.
public enum CloudBackupName {
    public static let kept = 7
    private static let start = "Olc Stream "
    private static let end = ".olcyedek"

    public static func name(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return start + String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0) + end
    }

    public static func isBackup(_ name: String) -> Bool { name.hasSuffix(end) }

    /// Silinecek eski yedekler. Adı uygulamanın verdiği gibi olmayan dosyaya dokunulmaz.
    public static func expired(_ files: [PCloudFile]) -> [PCloudFile] {
        let own = files.filter { file in
            guard file.name.hasPrefix(start), file.name.hasSuffix(end) else { return false }
            let day = file.name.dropFirst(start.count).dropLast(end.count)
            return day.count == 10 && day.allSatisfy { $0 == "-" || ("0"..."9").contains($0) }
        }
        return Array(own.sorted { $0.name > $1.name }.dropFirst(kept))
    }
}
