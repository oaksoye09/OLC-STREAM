import Testing
@testable import StreamCore

@Test func openingNeverInventsSnowOrRain() {
    for month in 1...12 {
        let sky = Sky(lastCode: nil, isRecent: false, month: month)
        #expect(sky != .snow && sky != .rain)
    }
    #expect(Sky(lastCode: 73, isRecent: true, month: 7) == .snow)
    #expect(Sky(lastCode: 73, isRecent: false, month: 1) == .cloudy)
    #expect(Sky(lastCode: 0, isRecent: false, month: 1) == .clear)
}
