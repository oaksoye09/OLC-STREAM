import Foundation
import Testing
@testable import StreamCore

private actor Cloud: HTTPFetching {
    var answers: [String: String]
    private(set) var requests: [HTTPRequest] = []

    init(_ answers: [String: String]) { self.answers = answers }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard let answer = answers[request.url.lastPathComponent] else { throw SourceError.httpStatus(404) }
        return Data(answer.utf8)
    }
}

private let session = PCloudSession(token: "gizli", host: "eapi.pcloud.com")
private let folder = #"{"result":0,"metadata":{"folderid":42,"name":"Olc Stream","isfolder":true}}"#

@Test func pCloudReadsSessionFromRedirect() throws {
    let url = try #require(URL(string: "olcstream://pcloud#access_token=abc&token_type=bearer&uid=1&state=s1&locationid=2&hostname=eapi.pcloud.com"))
    #expect(try PCloudClient.session(from: url, state: "s1") == PCloudSession(token: "abc", host: "eapi.pcloud.com"))
    #expect(throws: SourceError.unexpectedResponse) { try PCloudClient.session(from: url, state: "baska") }
    let foreign = try #require(URL(string: "olcstream://pcloud#access_token=abc&state=s1&hostname=kotu.example.com"))
    #expect(throws: SourceError.unexpectedResponse) { try PCloudClient.session(from: foreign, state: "s1") }
    let denied = try #require(URL(string: "olcstream://pcloud#error=access_denied&state=s1"))
    #expect(throws: PCloudError.denied) { try PCloudClient.session(from: denied, state: "s1") }
}

@Test func pCloudUploadsIntoOwnFolder() async throws {
    let cloud = Cloud(["createfolderifnotexists": folder, "uploadfile": #"{"result":0,"fileids":[7],"metadata":[]}"#])
    try await PCloudClient(http: cloud).upload(Data("icerik".utf8), name: "a.olcyedek", session)
    let requests = await cloud.requests
    #expect(requests.allSatisfy { $0.url.host() == "eapi.pcloud.com" && $0.url.query() == nil })
    let body = String(decoding: try #require(requests.last?.body), as: UTF8.self)
    #expect(body.contains("name=\"folderid\"\r\n\r\n42\r\n"))
    #expect(body.contains("filename=\"a.olcyedek\""))
    #expect(body.contains("\r\n\r\nicerik\r\n--"))
}

@Test func pCloudListsAndDownloads() async throws {
    let list = #"{"result":0,"metadata":{"folderid":42,"contents":[{"name":"alt","isfolder":true,"folderid":5},{"name":"eski","isfolder":false,"fileid":1,"size":3,"modified":"Wed, 02 Oct 2013 14:29:11 +0000"},{"name":"yeni","isfolder":false,"fileid":2,"size":4,"modified":"Thu, 03 Oct 2013 14:29:11 +0000"}]}}"#
    let cloud = Cloud([
        "createfolderifnotexists": folder, "listfolder": list, "yeni": "veri",
        "getfilelink": #"{"result":0,"hosts":["p-lux1.pcloud.com"],"path":"\/x\/yeni"}"#,
    ])
    let client = PCloudClient(http: cloud)
    let files = try await client.files(session)
    #expect(files.map(\.name) == ["yeni", "eski"])
    #expect(try await client.download(files[0], session) == Data("veri".utf8))
}

@Test func pCloudErrors() async {
    for (code, error) in [(2094, PCloudError.signedOut), (2008, .full), (5000, .refused(5000))] {
        let cloud = Cloud(["userinfo": #"{"result":\#(code),"error":"x"}"#])
        await #expect(throws: error) { try await PCloudClient(http: cloud).email(session) }
    }
}

@Test func oldCloudBackupsExpire() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    #expect(CloudBackupName.name(for: Date(timeIntervalSince1970: 0), calendar: calendar) == "Olc Stream 1970-01-01.olcyedek")
    let days = (1...9).map { PCloudFile(id: $0, name: "Olc Stream 2027-01-0\($0).olcyedek", size: 1, modified: nil) }
    let own = PCloudFile(id: 99, name: "Olc Stream elle.olcyedek", size: 1, modified: nil)
    #expect(CloudBackupName.expired(days + [own]).map(\.id) == [2, 1])
}
