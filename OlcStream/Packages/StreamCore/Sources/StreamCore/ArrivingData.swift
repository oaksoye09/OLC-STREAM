/// Telefona inen veriyi saniye saniye izler. Yavaş ağda yüklenen film bozuk sanılıp baştan başlatılmaz.
public struct ArrivingData: Sendable {
    /// Veri geliyor sayılması için beş saniyede inmesi gereken.
    static let enough: UInt64 = 150_000
    /// Veri gelirken bir oynatıcı en çok bu kadar saniye beklenir.
    public static let longestWait = 90

    private var last: UInt64?
    private var recent: [UInt64] = []
    /// Oynatıcı açıldığından beri inen.
    public private(set) var total: UInt64 = 0

    public init() {}

    /// Saniyede bir, telefonun sayacıyla çağrılır. Sayaç 32 bittir, başa dönebilir.
    public mutating func note(counter: UInt32) {
        let now = UInt64(counter)
        defer { last = now }
        guard let last else { return }
        var change = now >= last ? now - last : now + (1 << 32) - last
        // Ağ değişince sayaç geriye gider, bu inen veri değildir.
        if change > 1 << 30 { change = 0 }
        total += change
        recent = recent.suffix(4) + [change]
    }

    public var isArriving: Bool { recent.reduce(0, +) >= Self.enough }

    /// Açılan oynatıcı daha beklensin mi. `plenty` kadar veri inip de açılmadıysa sorun ağda değildir.
    public func keepsWaiting(second: Int, usual: Int, plenty: UInt64) -> Bool {
        second < usual || (isArriving && total < plenty && second < Self.longestWait)
    }
}
