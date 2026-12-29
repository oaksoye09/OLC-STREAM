import StreamCore
import SwiftUI

/// Trakt hesabını bağlama.
struct TraktView: View {
    @State private var trakt = TraktAccount.shared
    @AppStorage(TraktAccount.clientKey) private var savedID = ""
    @AppStorage(TraktAccount.reportsKey) private var reports = true
    @AppStorage(TraktAccount.readsKey) private var reads = true
    @State private var clientID = ""

    private var typedID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if trakt.isConnected {
                connected
            } else if let code = trakt.code {
                approval(code)
            } else {
                signIn
                steps
            }
            if let problem = trakt.problem {
                Section { Text(problem).font(.footnote).foregroundStyle(.red) }
            }
            Section {
            } footer: {
                Text("OLC STREAM uses Trakt but is not endorsed or certified by Trakt.")
            }
        }
        .navigationTitle("Trakt")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { clientID = savedID }
    }

    @ViewBuilder
    private var connected: some View {
        Section {
            LabeledContent("Durum", value: "Bağlı")
            if !trakt.waiting.isEmpty { LabeledContent("Gönderilmeyi bekleyen", value: "\(trakt.waiting.count)") }
        }
        Section {
            Toggle("İzlediklerimi Trakt'a gönder", isOn: $reports)
            Toggle("Trakt'ta izlenenleri işaretle", isOn: $reads)
        } footer: {
            Text("Bir film veya dizinin sayfasını açınca Trakt'ta izlenmiş olanlar burada da izlendi olur. IMDb kaydı bulunamayan içerik gönderilmez.")
        }
        Section { Button("Bağlantıyı kes", role: .destructive) { trakt.disconnect() } }
    }

    private func approval(_ code: TraktCode) -> some View {
        Section {
            Text(code.userCode)
                .font(.largeTitle.monospaced().bold())
                .frame(maxWidth: .infinity)
                .textSelection(.enabled)
            Button("Kodu kopyala", systemImage: "doc.on.doc") { UIPasteboard.general.string = code.userCode }
            Link(destination: code.page) { Label("Trakt sayfasını aç", systemImage: "safari") }
            Button("Vazgeç", role: .cancel) { trakt.cancelSignIn() }
        } footer: {
            Text("Açılan sayfada Trakt hesabına gir ve bu kodu yaz. Onaylayınca buraya dön, bağlantı kendiliğinden tamamlanır.")
        }
    }

    private var signIn: some View {
        Section {
            TextField("Client ID", text: $clientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                savedID = typedID
                trakt.connect()
            } label: {
                if trakt.isStarting { ProgressView() } else { Text("Trakt'a bağlan") }
            }
            .disabled(typedID.isEmpty || trakt.isStarting)
        }
    }

    private var steps: some View {
        Section {
            Link("1. Trakt geliştirici sayfasını aç", destination: URL(string: "https://developer.trakt.tv/apps")!)
            Text("2. GitHub hesabını bir kez bağla, sonra Create app'e dokun.")
            Text("3. Ada OLC STREAM, Redirect URIs alanına şunu yaz:")
            Button(TraktClient.redirect, systemImage: "doc.on.doc") { UIPasteboard.general.string = TraktClient.redirect }
            Text("4. Çıkan Client ID'yi kopyalayıp yukarıya yapıştır.")
        } header: {
            Text("Client ID nasıl alınır?")
        } footer: {
            Text("Ücretsizdir ve bir kez yapılır.")
        }
    }
}
