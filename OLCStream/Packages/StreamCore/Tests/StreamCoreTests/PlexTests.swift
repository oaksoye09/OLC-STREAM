import Foundation
import Testing

@testable import StreamCore

/// Adresin yoluna göre hazır yanıt verir, gelen istekleri saklar.
private actor FakePlex: HTTPFetching {
    let responses: [String: String]
    private(set) var requests: [HTTPRequest] = []

    init(_ responses: [String: String]) {
        self.responses = responses
    }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard let body = responses["\(request.url.host ?? "")\(request.url.path)"] else { throw SourceError.unreachable }
        return Data(body.utf8)
    }
}

private let device = PlexDevice(clientID: "cihaz")
private let resources = #"""
    [{"name":"Telefon","clientIdentifier":"p","provides":"player","connections":[]},
     {"name":"Ev","clientIdentifier":"s1","provides":"server","accessToken":"sunucu-anahtari",
      "connections":[{"uri":"https://kapali.test:32400","relay":false},{"uri":"https://ev.test:32400","local":true,"relay":false}]}]
    """#

@Suite struct PlexTests {
    @Test func signsInThroughBrowser() async throws {
        let http = FakePlex([
            "plex.tv/api/v2/pins": #"{"id":5,"code":"abc"}"#,
            "plex.tv/api/v2/pins/5": #"{"id":5,"code":"abc","authToken":"kullanici"}"#,
            "clients.plex.tv/api/v2/resources": resources,
        ])
        let signIn = PlexSignIn(device: device, http: http)
        let pin = try await signIn.requestPin()
        #expect(await http.requests.first?.method == "POST")
        let page = signIn.approvalPage(for: pin).absoluteString
        #expect(page == "https://app.plex.tv/auth#?clientID=cihaz&code=abc&context%5Bdevice%5D%5Bproduct%5D=OLC%20STREAM")
        let token = try #require(try await signIn.userToken(for: pin))
        #expect(try await signIn.servers(userToken: token).map(\.name) == ["Ev"])
    }

    @Test func waitsForApproval() async throws {
        let http = FakePlex([
            "plex.tv/api/v2/pins": #"{"id":5,"code":"abc"}"#,
            "plex.tv/api/v2/pins/5": #"{"id":5,"code":"abc","authToken":null}"#,
        ])
        let signIn = PlexSignIn(device: device, http: http)
        #expect(try await signIn.userToken(for: signIn.requestPin()) == nil)
    }

    private func connect(_ extra: [String: String]) async throws -> PlexClient {
        let base = [
            "clients.plex.tv/api/v2/resources": resources,
            "ev.test/identity": #"{"MediaContainer":{"machineIdentifier":"s1"}}"#,
        ]
        let http = FakePlex(base.merging(extra) { $1 })
        return try await PlexClient.connect(PlexAccess(device: device, userToken: "k", serverID: "s1"), http: http)
    }

    @Test func picksReachableAddress() async throws {
        let client = try await connect([:])
        #expect(client.server.absoluteString == "https://ev.test:32400")
        #expect(client.token == "sunucu-anahtari")
    }

    @Test func readsLibraryWithGenres() async throws {
        let client = try await connect([
            "ev.test/library/sections": #"{"MediaContainer":{"Directory":[{"key":"1","type":"movie","title":"Filmler"},{"key":"2","type":"artist","title":"Müzik"}]}}"#,
            "ev.test/library/sections/1/all": #"{"MediaContainer":{"totalSize":1,"Metadata":[{"ratingKey":"7","title":"Film","thumb":"/library/metadata/7/thumb/1","Genre":[{"tag":"Horror"},{"tag":"Thriller"}]}]}}"#,
        ])
        let catalog = try await client.catalog(for: .movie)
        #expect(catalog.sections.map(\.category.name) == ["Filmler"])
        #expect(catalog.genres.map(\.genre) == [.horror, .thriller])
        // Anahtar listede saklanmaz, yalnızca gösterilirken eklenir.
        let artwork = try #require(catalog.item(id: "movie-7")?.artworkURL)
        #expect(!artwork.absoluteString.contains("sunucu-anahtari"))
        #expect(client.authorized(artwork).absoluteString.hasSuffix("?X-Plex-Token=sunucu-anahtari"))
        let other = try #require(URL(string: "https://baska.test/a.png"))
        #expect(client.authorized(other) == other)
    }

    @Test func findsOriginalFile() async throws {
        let client = try await connect([
            "ev.test/library/metadata/7": #"{"MediaContainer":{"Metadata":[{"ratingKey":"7","title":"Film","Media":[{"id":1,"Part":[{"id":2,"key":"/library/parts/2/3/file.mkv","file":"/filmler/Film.mkv","size":4000000000}]}]}]}}"#
        ])
        let file = try await client.file(id: 7)
        #expect(file.request.url.absoluteString == "https://ev.test:32400/library/parts/2/3/file.mkv?download=1")
        #expect(file.request.headers["X-Plex-Token"] == "sunucu-anahtari")
        #expect(file.fileExtension == "mkv")
        #expect(file.size == 4_000_000_000)
    }

    @Test func reportsRefusedPlayback() async throws {
        let client = try await connect([
            "ev.test/video/:/transcode/universal/decision": #"{"MediaContainer":{"generalDecisionCode":2000,"generalDecisionText":"Neither direct play nor conversion is available"}}"#
        ])
        await #expect(throws: SourceError.playbackRefused(reason: "Neither direct play nor conversion is available")) {
            try await client.playbackURL(id: 1)
        }
    }
}
