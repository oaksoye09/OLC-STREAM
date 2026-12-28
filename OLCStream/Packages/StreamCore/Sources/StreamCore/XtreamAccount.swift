import Foundation

/// Kullanıcının kendi sağlayıcısından aldığı Xtream Codes hesabı.
public struct XtreamAccount: Codable, Hashable, Sendable {
    /// Yolu ve sorgusu temizlenmiş sunucu adresi, örneğin `http://ornek.test:8080`.
    public let server: URL
    public let username: String
    public let password: String

    /// `http://` veya `https://` yazılmamışsa güvenli bağlantı varsayılır.
    public init(server address: String, username: String, password: String) throws(SourceError) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !password.isEmpty else { throw .missingCredentials }

        let withScheme = address.contains("://") ? address : "https://\(address)"
        guard var parts = URLComponents(string: withScheme),
            let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = parts.host, !host.isEmpty
        else { throw .invalidAddress }

        parts.scheme = scheme
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        var path = parts.path
        for script in ["/player_api.php", "/get.php", "/xmltv.php"] where path.hasSuffix(script) {
            path.removeLast(script.count)
        }
        while path.hasSuffix("/") { path.removeLast() }
        parts.path = path

        guard let server = parts.url else { throw .invalidAddress }
        self.server = server
        self.username = username
        self.password = password
    }

    /// Sağlayıcıların verdiği `.../get.php?username=...&password=...` bağlantısını hesaba çevirir.
    public init?(playlistURL: URL) {
        guard playlistURL.path.hasSuffix("/get.php"),
            let query = URLComponents(url: playlistURL, resolvingAgainstBaseURL: false)?.queryItems,
            let username = query.first(where: { $0.name == "username" })?.value,
            let password = query.first(where: { $0.name == "password" })?.value,
            let account = try? XtreamAccount(
                server: playlistURL.absoluteString, username: username, password: password)
        else { return nil }
        self = account
    }

    public var usesEncryption: Bool { server.scheme == "https" }

    /// Aynı hesabın şifresiz (http) sürümü.
    public var withoutEncryption: XtreamAccount? {
        guard var parts = URLComponents(url: server, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "http"
        return parts.string.flatMap { try? XtreamAccount(server: $0, username: username, password: password) }
    }

    func apiURL(action: String? = nil, parameters: [(String, String)] = []) -> URL {
        var query = [("username", username), ("password", password)]
        if let action { query.append(("action", action)) }
        query += parameters
        return url(appending: "/player_api.php?\(query.urlQuery)")
    }

    /// iPhone'un oynatıcısı ham MPEG-TS açamadığı için canlı yayın HLS olarak istenir.
    public func liveURL(id: Int) -> URL {
        streamURL(folder: "live", id: id, fileExtension: "m3u8")
    }

    /// Aynı yayının ham MPEG-TS hâli. HLS'i iPhone'un oynatıcısında açılmayan 4K yayınlar gömülü oynatıcıyla buradan açılır.
    public func rawLiveURL(id: Int) -> URL {
        streamURL(folder: "live", id: id, fileExtension: "ts")
    }

    public func movieURL(id: Int, fileExtension: String) -> URL {
        streamURL(folder: "movie", id: id, fileExtension: fileExtension)
    }

    public func episodeURL(id: Int, fileExtension: String) -> URL {
        streamURL(folder: "series", id: id, fileExtension: fileExtension)
    }

    private func streamURL(folder: String, id: Int, fileExtension: String) -> URL {
        url(appending: "/\(folder)/\(username.percentEncoded)/\(password.percentEncoded)/\(id).\(fileExtension.percentEncoded)")
    }

    private func url(appending suffix: String) -> URL {
        // Sunucu adresi doğrulandı ve ekler yüzde kodlu olduğu için bu adres her zaman geçerlidir.
        URL(string: server.absoluteString + suffix)!
    }
}

extension XtreamAccount: CustomStringConvertible, CustomDebugStringConvertible {
    /// Parolanın günlüklere düşmesini önler.
    public var description: String { "XtreamAccount(gizli)" }
    public var debugDescription: String { description }
}

extension [(String, String)] {
    var urlQuery: String {
        map { "\($0.0.percentEncoded)=\($0.1.percentEncoded)" }.joined(separator: "&")
    }
}

extension String {
    var percentEncoded: String {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}
