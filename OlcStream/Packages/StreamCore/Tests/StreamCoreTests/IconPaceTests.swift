import Foundation
import Testing
@testable import StreamCore

struct IconPaceTests {
    @Test func suresiGelinceDegisir() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let evening = Date(timeIntervalSince1970: 20 * 3600)
        func isDue(_ hours: Int, after passed: Double) -> Bool {
            IconPace.isDue(last: evening, hours: hours, now: evening.addingTimeInterval(passed * 3600), calendar: calendar)
        }
        #expect(!isDue(1, after: 0.9))
        #expect(isDue(1, after: 1))
        #expect(!isDue(12, after: 11))
        #expect(!isDue(24, after: 3))
        #expect(isDue(24, after: 5))
        #expect(!isDue(48, after: 5))
        #expect(isDue(48, after: 29))
        #expect(IconPace.isDue(last: nil, hours: 48))
    }

    @Test func siradakiBastanBaslar() {
        #expect(IconPace.next(after: 2, in: [1, 2, 3]) == 3)
        #expect(IconPace.next(after: 3, in: [1, 2, 3]) == 1)
        #expect(IconPace.next(after: 9, in: [1, 2, 3]) == 1)
        #expect(IconPace.next(after: 1, in: [Int]()) == nil)
    }
}
