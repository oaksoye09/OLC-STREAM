import Foundation
import Testing

@testable import StreamCore

private struct CameraServer: HTTPFetching {
    let host: String
    let body: String

    func data(for request: HTTPRequest) async throws -> Data {
        guard request.url.host == host else { throw SourceError.unreachable }
        return Data(body.utf8)
    }
}

struct TrafficCameraTests {
    @Test func readsWorkingCaliforniaStreams() async throws {
        func entry(_ name: String, _ place: String, _ stream: String, inService: String = "true") -> String {
            #"{"cctv":{"location":{"locationName":"\#(name)","nearbyPlace":"\#(place)"},"inService":"\#(inService)","imageData":{"streamingVideoURL":"\#(stream)","static":{"currentImageURL":"https://k.test/a.jpg"}}}}"#
        }
        let entries = [
            entry("I-5 : (3) Olive Ave", "Burbank", "https://k.test/b/playlist.m3u8"),
            entry("I-110 : (196) Avenue 26 Off Ramp", "Alhambra", "https://k.test/a/playlist.m3u8"),
            entry("Yalnızca fotoğraf", "Burbank", ""),
            entry("Bozuk", "Burbank", "https://k.test/c/playlist.m3u8", inService: "false"),
            #"{"cctv":{}}"#,
        ]
        let body = "{\"data\":[" + entries.joined(separator: ",") + "]}"
        let cameras = try await CameraRegion.losAngeles.cameras(http: CameraServer(host: "cwwp2.dot.ca.gov", body: body))
        #expect(cameras.map(\.name) == ["I-110: Avenue 26 Off Ramp", "I-5: Olive Ave"])
        #expect(cameras.first?.place == "Alhambra")
        #expect(cameras.first?.picture?.absoluteString == "https://k.test/a.jpg")
    }

    @Test func readsAvailableLondonCameras() async throws {
        func entry(_ id: String, _ name: String, _ available: String) -> String {
            #"{"id":"\#(id)","commonName":"\#(name)","additionalProperties":[{"key":"available","value":"\#(available)"},{"key":"videoUrl","value":"https://k.test/\#(id).mp4"}]}"#
        }
        let body = "[\(entry("1", "Piccadilly Circus", "true")),\(entry("2", "Kapalı", "false")),\(entry("3", "Ferry Lane", "true"))]"
        let cameras = try await CameraRegion.london.cameras(http: CameraServer(host: "api.tfl.gov.uk", body: body))
        #expect(cameras.map(\.name) == ["Ferry Lane", "Piccadilly Circus"])
    }
}
