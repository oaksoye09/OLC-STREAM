import Testing
@testable import StreamCore

@Suite struct ArrivingDataTests {
    private func flow(perSecond: UInt32, seconds: Int, from start: UInt32 = 1000) -> ArrivingData {
        var data = ArrivingData()
        for second in 0...seconds { data.note(counter: start &+ perSecond &* UInt32(second)) }
        return data
    }

    @Test func slowNetworkIsWaitedFor() {
        // 4 Mbit
        let data = flow(perSecond: 500_000, seconds: 12)
        #expect(data.isArriving)
        #expect(data.keepsWaiting(second: 12, usual: 8, plenty: 40_000_000))
        #expect(!data.keepsWaiting(second: 90, usual: 8, plenty: 40_000_000))
    }

    @Test func silentServerIsLeftAtTheUsualTime() {
        let data = flow(perSecond: 500, seconds: 8)
        #expect(data.keepsWaiting(second: 7, usual: 8, plenty: 40_000_000))
        #expect(!data.keepsWaiting(second: 8, usual: 8, plenty: 40_000_000))
    }

    @Test func plentyOfDataWithoutOpeningIsThePlayersFault() {
        let data = flow(perSecond: 6_000_000, seconds: 8)
        #expect(!data.keepsWaiting(second: 8, usual: 8, plenty: 40_000_000))
    }

    @Test func stoppedDataIsNoticed() {
        var data = flow(perSecond: 500_000, seconds: 10, from: 0)
        for _ in 0..<5 { data.note(counter: 5_000_000) }
        #expect(!data.isArriving)
    }

    @Test func counterMayWrapOrReset() {
        let wrapped = flow(perSecond: 500_000, seconds: 5, from: .max - 1_000_000)
        #expect(wrapped.total == 2_500_000)
        var reset = flow(perSecond: 500_000, seconds: 5, from: 1_000_000)
        reset.note(counter: 10)
        #expect(reset.total == 2_500_000)
    }
}
