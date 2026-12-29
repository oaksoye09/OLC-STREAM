import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Sendable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data?

    public init(url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }
}

public protocol HTTPFetching: Sendable {
    func data(for request: HTTPRequest) async throws -> Data
}

extension HTTPFetching {
    public func data(from url: URL) async throws -> Data {
        try await data(for: HTTPRequest(url: url))
    }
}

/// Ekranda gösterilebilecek hatalar. Adreslerde parola bulunduğu için hiçbiri adres taşımaz.
public enum SourceError: Error, Equatable, Sendable {
    case invalidAddress
    case invalidCredentials
    case invalidMAC
    case accountInactive(status: String)
    case unreachable
    case secureConnectionFailed
    case httpStatus(Int)
    case unexpectedResponse
    case notAPlaylist
    case missingCredentials
    /// Sunucu oynatmayı kabul etmedi, örneğin Plex'in uzaktan izleme üyeliği yok.
    case playbackRefused(reason: String)
    /// Sitenin Cloudflare doğrulaması geçilemedi; sayfa içeriği gelmedi.
    case cloudflare
    case siteUnavailable(status: Int)
}

public struct URLSessionFetcher: HTTPFetching {
    private let session: URLSession

    public init() {
        // Adresler parola içerdiği için yanıtlar diske önbelleklenmez.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    public func data(for request: HTTPRequest) async throws -> Data {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.allHTTPHeaderFields = request.headers
        urlRequest.httpBody = request.body
        // Elle verilen çerezin yerine sunucunun gönderdikleri geçmesin.
        urlRequest.httpShouldHandleCookies = request.headers["Cookie"] == nil
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                throw SourceError.secureConnectionFailed
            default:
                throw SourceError.unreachable
            }
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw SourceError.unexpectedResponse
        }
        switch status {
        case 200..<300: return data
        case 401: throw SourceError.invalidCredentials
        default: throw SourceError.httpStatus(status)
        }
    }
}
