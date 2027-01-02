import StreamCore
import SwiftUI

/// İzlerken hesabın bağlantı sayısının durduğu köşe.
enum ConnectionSpot: String, CaseIterable, Identifiable {
    case topLeading = "solUst"
    case topTrailing = "sagUst"
    case bottomLeading = "solAlt"
    case bottomTrailing = "sagAlt"

    static let storageKey = "baglantiYeri"
    static let enabledKey = "baglantiBilgisi"

    var id: Self { self }

    var name: String {
        switch self {
        case .topLeading: tr("Sol üst")
        case .topTrailing: tr("Sağ üst")
        case .bottomLeading: tr("Sol alt")
        case .bottomTrailing: tr("Sağ alt")
        }
    }

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }
}

/// Hesapta şu an açık olan ve izin verilen bağlantı, yarım dakikada bir sorulur. Sunucu bildirmezse görünmez.
struct ConnectionBadge: View {
    let sourceID: UUID?
    /// Oynatıcının kendi katmanı uygulamanın ortamını almaz, elden verilir.
    let model: AppModel
    var sideSpace: CGFloat = 12
    var bottomSpace: CGFloat = 10
    @AppStorage(ConnectionSpot.enabledKey) private var isOn = false
    @AppStorage(ConnectionSpot.storageKey) private var spot = ConnectionSpot.topLeading
    @State private var text: String?

    var body: some View {
        if isOn {
            ZStack {
                if let text {
                    Label(text, systemImage: "person.2.fill")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.8), radius: 3)
                        .accessibilityLabel(tr("Hesaptaki bağlantı: \(text)"))
                }
            }
            .padding(.top, 10)
            .padding(.bottom, bottomSpace)
            .padding(.horizontal, sideSpace)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: spot.alignment)
            .allowsHitTesting(false)
            .task(id: sourceID) { await follow() }
        }
    }

    private func follow() async {
        text = nil
        while !Task.isCancelled {
            await read()
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func read() async {
        guard let source = model.sources.first(where: { $0.id == sourceID }) else { return }
        guard let status = try? await model.accountReport(of: source).status, let most = status.maxConnections else { return }
        text = "\(status.activeConnections ?? 0) / \(most)"
    }
}
