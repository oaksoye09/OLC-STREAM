import Foundation
import Testing

@testable import StreamCore

struct AccountServiceTests {
    private actor Server: HTTPFetching {
        private(set) var requests: [HTTPRequest] = []
        let answer: Result<String, SourceError>

        init(_ answer: Result<String, SourceError>) { self.answer = answer }

        func data(for request: HTTPRequest) async throws -> Data {
            requests.append(request)
            return Data(try answer.get().utf8)
        }
    }

    private func service(_ server: Server) throws -> AccountService {
        let url = try #require(URL(string: "https://ornek.supabase.test"))
        return AccountService(project: .init(url: url, key: "acik"), app: "olcstream", http: server)
    }

    private let session = #"{"access_token":"a","refresh_token":"r"}"#

    @Test func verifiesCode() async throws {
        let server = Server(.success(session))
        #expect(try await service(server).verify(code: "123456", email: "a@b.c", kind: .signUp).refreshToken == "r")
        let request = try #require(await server.requests.first)
        #expect(request.url.absoluteString == "https://ornek.supabase.test/auth/v1/verify")
        #expect(request.method == "POST")
        #expect(request.headers["apikey"] == "acik")
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.body))
        #expect(body == ["type": "email", "email": "a@b.c", "token": "123456"])
    }

    @Test func explainsRefusals() async throws {
        await #expect(throws: AccountError.wrongLogin) {
            try await service(Server(.failure(.httpStatus(400)))).signIn(email: "a", password: "b")
        }
        await #expect(throws: AccountError.codeRejected) {
            try await service(Server(.failure(.httpStatus(403)))).verify(code: "1", email: "a", kind: .recovery)
        }
        await #expect(throws: AccountError.tooMany) {
            try await service(Server(.failure(.httpStatus(429)))).signUp(email: "a", password: "b")
        }
        await #expect(throws: SourceError.unreachable) {
            try await service(Server(.failure(.unreachable))).renew("r")
        }
        await #expect(throws: SourceError.httpStatus(503)) {
            try await service(Server(.failure(.httpStatus(503)))).renew("r")
        }
    }

    @Test func savesOnlyOverKnownVersion() async throws {
        let session = try JSONDecoder().decode(AccountService.Session.self, from: Data(session.utf8))
        let server = Server(.success(#"[{"tarih":"yeni"}]"#))
        #expect(try await service(server).save("x", replacing: "2026-12-29T00:31:11.5+00:00", session) == "yeni")
        let request = try #require(await server.requests.first)
        #expect(request.method == "PATCH")
        #expect(request.url.absoluteString.contains("tarih=eq.2026%2D12%2D29T00%3A31%3A11%2E5%2B00%3A00"))
        #expect(request.headers["Authorization"] == "Bearer a")
        // Başka telefon araya girdi.
        #expect(try await service(Server(.success("[]"))).save("x", replacing: "eski", session) == nil)
        #expect(try await service(Server(.failure(.httpStatus(409)))).save("x", replacing: nil, session) == nil)
        await #expect(throws: SourceError.httpStatus(413)) {
            try await service(Server(.failure(.httpStatus(413)))).save("x", replacing: nil, session)
        }
    }

    @Test func mergesTwoPhones() {
        // İlk eşitleme: kimse bir şey kaybetmez.
        #expect(SyncChanges(local: ["a": "1"], remote: ["b": "1"], base: nil) == changes(added: ["b"]))
        let base = ["a": "1", "b": "1", "c": "1"]
        // a burada silindi, b orada silindi, c orada değişti, d orada eklendi, e burada eklendi.
        let local = ["b": "1", "c": "1", "e": "1"]
        let remote = ["a": "1", "c": "2", "d": "1"]
        let merged = SyncChanges(local: local, remote: remote, base: base)
        #expect(merged.added == ["d"])
        #expect(merged.removed == ["b"])
        #expect(merged.updated == ["c"])
        // İki tarafta da değişen burada olduğu gibi kalır, burada değişip orada silinen silinmez.
        #expect(SyncChanges(local: ["a": "2"], remote: ["a": "3"], base: ["a": "1"]) == changes())
        #expect(SyncChanges(local: ["a": "2"], remote: [:], base: ["a": "1"]) == changes())
    }

    private func changes(added: [String: String] = [:]) -> SyncChanges { SyncChanges(local: [:], remote: added, base: nil) }
    private func changes(added: [String]) -> SyncChanges { changes(added: Dictionary(uniqueKeysWithValues: added.map { ($0, "1") })) }
}
