import Observation

/// Oynatıcının üstünde kısa süre görünen yazı: küçük pencerenin neden açılamadığı, görüntü iyileştirmenin ne yaptığı.
@MainActor
@Observable
final class FloatNotice {
    static let shared = FloatNotice()
    private(set) var text: String?
    private(set) var symbol = "pip"
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ reason: String, symbol: String = "pip", seconds: Double = 6) {
        text = reason
        self.symbol = symbol
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { text = nil }
        }
    }
}
