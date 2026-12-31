import Foundation
import Testing
@testable import StreamCore

struct TideStormTests {
    private func hours(_ heights: [Double]) -> [Tide.Point] {
        heights.enumerated().map { Tide.Point(date: Date(timeIntervalSince1970: Double($0.offset) * 3600), height: $0.element) }
    }

    @Test func turnsAreFoundBetweenHours() throws {
        let points = hours((0..<30).map { cos((Double($0) - 2.3) * 2 * .pi / 12.4) })
        let tide = Tide(points: points, distance: 0)
        let first = try #require(tide.turns.first)
        #expect(first.isHigh)
        #expect(abs(first.date.timeIntervalSince1970 - 2.3 * 3600) < 300)
        #expect(abs(first.height - 1) < 0.01)
        #expect(tide.turns.map(\.isHigh) == [true, false, true, false, true])
        #expect(tide.isRising(at: points[0].date) == true)
        #expect(tide.isRising(at: points[4].date) == false)
        #expect(tide.height(at: Date(timeIntervalSince1970: 1800)) == (points[0].height + points[1].height) / 2)
        #expect(tide.height(at: Date(timeIntervalSince1970: 1e6)) == nil)
    }

    @Test func landPointsAreSkipped() throws {
        let data = Data(#"[{"hourly":{"time":[0,3600],"sea_level_height_msl":[null,null]}},{"hourly":{"time":[0,3600],"sea_level_height_msl":[-0.25,0.1]}}]"#.utf8)
        let seas = try Tide.read(data)
        #expect(seas[0].isEmpty)
        #expect(seas[1].map(\.height) == [-0.25, 0.1])
    }

    @Test func ringsGrowOutwards() {
        let spots = Tide.spots(latitude: 39.9, longitude: 32.8)
        #expect(spots.count == 41)
        #expect(spots[0].latitude == 39.9)
        #expect(Tide.spots(latitude: 10, longitude: 179.95).count < 41)
    }

    private func storm(_ id: Int, _ name: String, current: Bool, end: String, wind: Double) -> String {
        """
        {"geometry":{"type":"Point","coordinates":[68.5,-16]},"properties":{"eventtype":"TC","eventid":\(id),"name":"\(name)","iscurrent":"\(current)",
        "todate":"\(end)","url":{"geometry":"https://example.com/\(id)"},"severitydata":{"severity":\(wind)}}}
        """
    }

    @Test func activeStormsComeFirst() throws {
        let old = storm(1, "Tropical Cyclone YANI-26", current: false, end: "2026-12-16T18:00:00", wind: 90)
        let last = storm(2, "Tropical Cyclone ZITA-26", current: false, end: "2026-12-25T06:00:00", wind: 70)
        let ended = try Storm.read(Data(#"{"features":[\#(old),\#(last)]}"#.utf8))
        #expect(ended.map(\.name) == ["Zita"])
        #expect(ended[0].end == Date(timeIntervalSince1970: 1_798_178_400))
        #expect(ended[0].latitude == -16)
        let weak = storm(3, "Tropical Cyclone ANA-27", current: true, end: "2026-12-30T06:00:00", wind: 100)
        let strong = storm(4, "Tropical Cyclone BO-27", current: true, end: "2026-12-30T06:00:00", wind: 200)
        #expect(try Storm.read(Data(#"{"features":[\#(old),\#(weak),\#(strong)]}"#.utf8)).map(\.id) == [4, 3])
    }

    @Test func trackIsReadFromOldToNew() throws {
        let data = Data(#"""
        {"features":[
        {"geometry":{"type":"Point","coordinates":[1,1]},"properties":{"Class":"Point_Centroid"}},
        {"geometry":{"type":"LineString","coordinates":[[3,0],[4,0]]},"properties":{"Class":"Line_Line_0","forecast":true}},
        {"geometry":{"type":"LineString","coordinates":[[2,0],[3,0]]},"properties":{"Class":"Line_Line_1","forecast":true}},
        {"geometry":{"type":"LineString","coordinates":[[1,0],[2,0]]},"properties":{"Class":"Line_Line_2","forecast":false}},
        {"geometry":{"type":"LineString","coordinates":[[0,0],[1,0]]},"properties":{"Class":"Line_Line_3","forecast":false}},
        {"geometry":{"type":"Polygon","coordinates":[[[2,-1],[4,1],[2,1]]]},"properties":{"Class":"Poly_Cones"}}]}
        """#.utf8)
        let track = try Storm.readTrack(data)
        #expect(track.past.map(\.longitude) == [0, 1, 2])
        #expect(track.forecast.map(\.longitude) == [2, 3, 4])
        #expect(track.now?.longitude == 2)
        #expect(track.cone.count == 3)
    }
}
