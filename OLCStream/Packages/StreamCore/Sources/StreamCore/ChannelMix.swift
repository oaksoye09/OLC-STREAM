import Foundation

extension Catalog {
    /// Her türden ve bütün hesaplardan karışık kanallar. Aynı `round` hep aynı kanalları verir.
    public func channelMix(round: Int, count: Int) -> [MediaItem] {
        var random = MixGenerator(state: UInt64(bitPattern: Int64(round)))
        var groups = liveSections
            .filter { $0.group != .radio && $0.group != .abroad }
            .map { $0.sections.flatMap(\.items) }
        if groups.allSatisfy(\.isEmpty) { groups = [sections.flatMap(\.items)] }
        var seen = Set<String>()
        var accounts: [UUID?: Int] = [:]
        var mix: [MediaItem] = []
        // Küçük listelerde aynı kanal yeniden çıkabilir, deneme sayısı bu yüzden sınırlı.
        for attempt in 0..<(count * 4) where mix.count < count && !groups.isEmpty {
            let group = groups[attempt % groups.count]
            guard let pick = group.randomElement(using: &random), seen.insert(pick.id).inserted else { continue }
            // Kanal birkaç hesapta varsa şimdiye kadar en az görünen hesabınki gösterilir.
            let choice = variants(of: pick).min { accounts[$0.sourceID, default: 0] < accounts[$1.sourceID, default: 0] } ?? pick
            accounts[choice.sourceID, default: 0] += 1
            mix.append(choice)
        }
        return mix
    }

    /// Kanallar listedeki sırasıyla, sayfa sayfa. Son sayfadan sonra başa döner.
    public func channelsInOrder(page: Int, count: Int) -> [MediaItem] {
        let grouped = liveSections.filter { $0.group != .radio && $0.group != .abroad }.flatMap(\.sections).flatMap(\.items)
        var seen = Set<String>()
        let channels = (grouped.isEmpty ? sections.flatMap(\.items) : grouped).filter { seen.insert($0.id).inserted }
        guard !channels.isEmpty, count > 0 else { return [] }
        let pages = (channels.count + count - 1) / count
        let start = (page % pages + pages) % pages * count
        return Array(channels[start..<min(start + count, channels.count)])
    }
}

/// SplitMix64: başlangıcı verilebilen küçük rastgele sayı üreteci.
private struct MixGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
