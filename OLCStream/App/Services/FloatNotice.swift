import Observation

/// Küçük pencere açılamayınca oynatıcının üstünde kısa süre görünen neden.
@MainActor
@Observable
final class FloatNotice {
    static let shared = FloatNotice()
    private(set) var text: String?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ reason: String) {
        text = reason
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { text = nil }
        }
    }
}
