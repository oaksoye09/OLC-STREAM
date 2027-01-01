import Foundation
import Testing
@testable import StreamCore

@Test func suresiDolanKanalSilinir() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let dates = ["eski": now.addingTimeInterval(-7200), "yeni": now.addingTimeInterval(-60), "silinmis": now, "ileri": now.addingTimeInterval(9000)]
    let kept = RecentChannels.remaining(["eski", "yeni", "tarihsiz", "ileri"], watchedAt: dates, hours: 1, now: now)
    #expect(Set(kept.keys) == ["yeni", "tarihsiz", "ileri"])
    #expect(kept["yeni"] == dates["yeni"])
    #expect(kept["tarihsiz"] == now)
    #expect(kept["ileri"] == now)
}

@Test func kapaliykenKanalSilinmez() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let dates = ["eski": now.addingTimeInterval(-9_000_000)]
    #expect(RecentChannels.remaining(["eski"], watchedAt: dates, hours: RecentChannels.off, now: now) == dates)
}
