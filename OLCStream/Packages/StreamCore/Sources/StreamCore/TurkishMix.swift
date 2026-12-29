import Foundation

/// Türkiye'deki radyolardan Türkçe şarkı çalan alt türler. Etiketler yabancı şarkı çalanları da içerdiğinden yalnızca ada bakılır.
public enum TurkishMix: String, CaseIterable, Sendable {
    case slow, nineties, nostalgia, rock, rap, acoustic

    public var title: String {
        switch self {
        case .slow: "Türkçe slow"
        case .nineties: "Türkçe 90'lar"
        case .nostalgia: "Türkçe nostalji"
        case .rock: "Türkçe rock"
        case .rap: "Türkçe rap"
        case .acoustic: "Türkçe akustik"
        }
    }

    func contains(_ name: String) -> Bool {
        let key = name.searchKey
        func has(_ parts: String...) -> Bool { parts.contains(where: key.contains) }
        return switch self {
        case .slow: has("slow", "romantik", "ask fm") && !has("lhoutte", "radyo slow time")
        // "Radyo 90.5" frekanstır.
        case .nineties: key.range(of: "(^|[^0-9.,])90(?![0-9.,])", options: .regularExpression) != nil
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
