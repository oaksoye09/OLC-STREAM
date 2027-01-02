import Foundation

/// Türkiye'deki radyolardan Türkçe şarkı çalan alt türler. Etiketler yabancı şarkı çalanları da içerdiğinden yalnızca ada bakılır.
public enum TurkishMix: String, CaseIterable, Sendable {
    case slow, sixties, seventies, eighties, nineties, twoThousands, nostalgia, rock, rap, acoustic

    public var title: String {
        switch self {
        case .slow: tr("Türkçe slow")
        case .sixties: tr("Türkçe 60'lar")
        case .seventies: tr("Türkçe 70'ler")
        case .eighties: tr("Türkçe 80'ler")
        case .nineties: tr("Türkçe 90'lar")
        case .twoThousands: tr("Türkçe 2000'ler")
        case .nostalgia: tr("Türkçe nostalji")
        case .rock: tr("Türkçe rock")
        case .rap: tr("Türkçe rap")
        case .acoustic: tr("Türkçe akustik")
        }
    }

    func contains(_ name: String) -> Bool {
        let key = name.searchKey
        func has(_ parts: String...) -> Bool { parts.contains(where: key.contains) }
        // "Radyo 90.5" frekanstır.
        func hasYear(_ year: String) -> Bool { key.range(of: "(^|[^0-9.,])\(year)(?![0-9.,])", options: .regularExpression) != nil }
        return switch self {
        case .slow: has("slow", "romantik", "ask fm") && !has("lhoutte", "radyo slow time")
        // Adında yılı yazan radyo çok az, o yılları da çalan eski şarkı radyoları eklenir.
        case .sixties: hasYear("60") || has("altmislar", "45lik", "altin sark")
        case .seventies: hasYear("70") || has("yetmisler", "45lik", "altin sark", "dejavu")
        case .eighties: hasYear("80") || has("seksen", "45lik", "dejavu")
        case .nineties: hasYear("90")
        // Son ikisi 90'lar ve 2000'leri birlikte çalar. "Energy 2000" yabancı şarkı çalar.
        case .twoThousands: has("radyo 2000", "tum zamanlarin", "dejavu")
        case .nostalgia: has("nostalji", "45lik", "altin sark", "tum zamanlarin", "dejavu")
        case .rock: has("rock") && has("turk")
        case .rap: key.split { !$0.isLetter && !$0.isNumber }.contains("rap")
        case .acoustic: has("akustik")
        }
    }
}

extension RadioDirectory {
    public func stations(of mix: TurkishMix) async throws -> [RadioStation] {
        try await stations(in: "TR").filter { mix.contains($0.name) }
    }
}
