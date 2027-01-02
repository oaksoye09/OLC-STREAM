import Foundation

/// iPhone, hazırlanması uzayan widget'ı kapatır ve yerinde gri kutular kalır. Süre dolunca yedek gösterilir, widget sonra yeniden dener.
/// Başlayan iş durdurulmaz: konum ve adres soran iPhone servisleri vazgeçmeyi dinlemez, beklenirse süre yine aşılır.
func inTime<Value: Sendable>(
    _ seconds: Double = 18, or spare: @autoclosure @escaping @Sendable () -> Value, _ work: @escaping @Sendable () async -> Value
) async -> Value {
    await withCheckedContinuation { continuation in
        let answer = FirstAnswer(continuation)
        Task { answer.give(await work()) }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            answer.give(spare())
        }
    }
}

/// İlk gelen cevap verilir, sonraki yok sayılır.
private final class FirstAnswer<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Value, Never>?

    init(_ waiting: CheckedContinuation<Value, Never>) { self.waiting = waiting }

    func give(_ value: Value) {
        let continuation = lock.withLock {
            defer { waiting = nil }
            return waiting
        }
        continuation?.resume(returning: value)
    }
}
