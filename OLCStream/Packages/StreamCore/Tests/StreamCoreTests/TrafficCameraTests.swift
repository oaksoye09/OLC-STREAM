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
        #expect(cameras.first?.region?.country == "ABD")
        #expect(cameras.first?.region?.area == "Los Angeles")
        #expect(CameraRegion.turkishViews.first?.region?.country == "Türkiye")
        #expect(CameraRegion.turkey.area == nil && CameraRegion.iceland.area == nil)
        #expect(cameras.first?.picture?.absoluteString == "https://k.test/a.jpg")
        // Liste telefonda saklanıp geri okunur.
        #expect(try JSONDecoder().decode([TrafficCamera].self, from: JSONEncoder().encode(cameras)) == cameras)
    }

    @Test func readsAvailableLondonCameras() async throws {
        func entry(_ id: String, _ name: String, _ available: String) -> String {
            #"{"id":"\#(id)","commonName":"\#(name)","additionalProperties":[{"key":"available","value":"\#(available)"},{"key":"videoUrl","value":"https://k.test/\#(id).mp4"}]}"#
        }
        let body = "[\(entry("1", "Piccadilly Circus", "true")),\(entry("2", "Kapalı", "false")),\(entry("3", "Ferry Lane", "true"))]"
        let cameras = try await CameraRegion.london.cameras(http: CameraServer(host: "api.tfl.gov.uk", body: body))
        #expect(cameras.map(\.name) == ["Ferry Lane", "Piccadilly Circus"])
    }

    @Test func readsActiveDelawareAndIowaStreams() async throws {
        let delaware = #"{"videoCameras":[{"urls":{"m3u8s":"https://k.test/1.m3u8"},"title":"W NORTH ST","county":"Kent","enabled":true,"status":"Active"},{"urls":{"m3u8s":"https://k.test/2.m3u8"},"title":"Kapalı","county":"Kent","enabled":true,"status":"Unavailable"}]}"#
        let first = try await CameraRegion.delaware.cameras(http: CameraServer(host: "tmc.deldot.gov", body: delaware))
        #expect(first.map(\.name) == ["W NORTH ST"])
        #expect(first.first?.stream?.absoluteString == "https://k.test/1.m3u8")

        let iowa = #"{"features":[{"attributes":{"ImageName":"I-35","ImageURL":"https://k.test/a.jpg","VideoURL":"https://k.test/a.m3u8","REGION":"Ames"}},{"attributes":{"ImageName":"Fotoğraf","ImageURL":"https://k.test/b.jpg","VideoURL":null,"REGION":"Ames"}}]}"#
        let second = try await CameraRegion.iowa.cameras(http: CameraServer(host: "services.arcgis.com", body: iowa))
        #expect(second.map(\.name) == ["I-35"])
    }

    @Test func readsPhotoCameras() async throws {
        let hongKong = """
            <image-list><image><district>Wan Chai</district><description>Queen&amp;s Road [H210F]</description><url>https://k.test/H210F.JPG</url></image>\
            <image><district>Eksik</district></image></image-list>
            """
        let first = try await CameraRegion.hongKong.cameras(http: CameraServer(host: "static.data.gov.hk", body: hongKong))
        #expect(first.map(\.name) == ["Queen&s Road"])
        #expect(first.first?.stream == nil)
        #expect(first.first?.picture?.absoluteString == "https://k.test/H210F.JPG")

        let zealand = #"{"response":{"camera":[{"name":"SH1 Tinwald ","direction":"Southbound","imageUrl":"/camera/714.jpg","offline":false,"underMaintenance":false,"region":{"name":"Canterbury"}},{"name":"Kapalı","imageUrl":"/camera/1.jpg","offline":true,"underMaintenance":false}]}}"#
        let second = try await CameraRegion.newZealand.cameras(http: CameraServer(host: "trafficnz.info", body: zealand))
        #expect(second.map(\.name) == ["SH1 Tinwald, Southbound"])

        let iceland = #"[{"Myndavel":"Hellisheiði","Skyring":"Hellisheiði séð til vesturs","Slod":"https://k.test/h.jpg"}]"#
        let third = try await CameraRegion.iceland.cameras(http: CameraServer(host: "gagnaveita.vegagerdin.is", body: iceland))
        #expect(third.map(\.place) == ["Hellisheiði"])
    }

    @Test func closedStreamIsNotOnAir() async throws {
        struct Streams: HTTPFetching {
            func data(for request: HTTPRequest) async throws -> Data {
                switch request.url.path {
                case "/acik/playlist.m3u8", "/kapali/playlist.m3u8":
                    Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nparca.m3u8\n".utf8)
                case "/acik/parca.m3u8": Data("#EXTM3U\n#EXTINF:4,\n1.ts\n".utf8)
                case "/bos/playlist.m3u8": Data("#EXTM3U\n".utf8)
                case "/yavas/playlist.m3u8":
                    try await { try await Task.sleep(for: .seconds(60)); return Data() }()
                default: throw SourceError.unreachable
                }
            }
        }
        func isOnAir(_ path: String) async -> Bool {
            let stream = URL(string: "https://k.test/\(path)")
            return await TrafficCamera(id: path, name: "", place: "", stream: stream, picture: nil)
                .isOnAir(http: Streams(), timeout: .milliseconds(200))
        }
        #expect(await isOnAir("acik/playlist.m3u8"))
        #expect(await !isOnAir("kapali/playlist.m3u8"))
        #expect(await !isOnAir("bos/playlist.m3u8"))
        #expect(await !isOnAir("yavas/playlist.m3u8"))
        #expect(await isOnAir("video.mp4"))
    }
}
