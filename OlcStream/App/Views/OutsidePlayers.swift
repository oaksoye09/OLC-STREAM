import StreamCore
import SwiftUI

/// Yayını telefondaki başka bir oynatıcıda açar.
enum OutsidePlayer: String, CaseIterable, Identifiable {
    case vlc = "VLC"
    case infuse = "Infuse"
    case nplayer = "nPlayer"
    case outplayer = "OutPlayer"

    var id: Self { self }

    func link(to stream: URL) -> URL? {
        guard let address = stream.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return switch self {
        case .vlc: URL(string: "vlc-x-callback://x-callback-url/stream?url=\(address)")
        case .infuse: URL(string: "infuse://x-callback-url/play?url=\(address)")
        case .nplayer: URL(string: "nplayer-\(stream.absoluteString)")
        case .outplayer: URL(string: "outplayer://\(stream.absoluteString)")
        }
    }

    /// İndirilen dosyayı başka uygulama okuyamaz.
    static func canOpen(_ stream: URL?) -> Bool {
        ["http", "https"].contains(stream?.scheme?.lowercased() ?? "")
    }
}

struct OutsidePlayersView: View {
    let stream: URL
    /// Öteki uygulama açılmadan önce görüntü durur.
    let pause: () -> Void
    /// Yayın artık öteki uygulamada.
    let handedOver: () -> Void
    @State private var missing: OutsidePlayer?

    var body: some View {
        List {
            Section {
                ForEach(OutsidePlayer.allCases) { player in
                    Button { open(player) } label: { Text(player.rawValue).foregroundStyle(Color.primary) }
                }
            } footer: {
                Text(tr("Uygulama telefonunda yüklü olmalı. Yayının adresi seçtiğin uygulamaya verilir, adreste hesabının kullanıcı adı ve parolası da bulunabilir. Kaldığın yer oraya taşınmaz."))
            }
        }
        .navigationTitle(tr("Başka oynatıcıda aç"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            tr("\(missing?.rawValue ?? "") açılamadı"), isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } })
        ) {
        } message: {
            Text(tr("Telefonunda yüklü olmayabilir."))
        }
    }

    private func open(_ player: OutsidePlayer) {
        guard let link = player.link(to: stream) else { return }
        pause()
        Task {
            if await UIApplication.shared.open(link) { handedOver() } else { missing = player }
        }
    }
}
