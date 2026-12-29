import Foundation
import Testing

@testable import StreamCore

struct WeatherChartTests {
    /// 28 Aralık 2026 23.00 ile 29 Aralık 02.00 arası, İstanbul saatiyle.
    private let answer = Data(
        """
        {"timezone":"Europe/Istanbul","hourly":{"time":[1798488000,1798491600,1798495200,1798498800],
        "temperature_2m":[7,8.4,9,null],"precipitation":[0,0.4,0.8,0],"visibility":[10000,20000,4000,6000],
        "relative_humidity_2m":[80,90,92,94],"wind_gusts_10m":[5,10,12,14]}}
        """.utf8)

    @Test func splitsHoursIntoDays() throws {
        let chart = try WeatherChart(data: answer)
        #expect(chart.days.count == 2)
        let today = try #require(chart.days.last)
        #expect(today.points(.temperature).map(\.id) == [0, 1])
        #expect(today.points(.visibility).first?.value == 20)
        #expect(today.gusts.count == 3)
        #expect(today.points(.pressure).isEmpty)
    }

    @Test func summarisesADay() throws {
        let today = try #require(WeatherChart(data: answer).days.last)
        #expect(today.summary(.temperature) == 9)
        #expect(today.summary(.humidity) == 92)
        #expect(abs(try #require(today.summary(.rain)) - 1.2) < 0.001)
        #expect(today.summary(.pressure) == nil)
        #expect(WeatherMeasure.rain.text(1.2) == "1,2 mm")
    }
}
