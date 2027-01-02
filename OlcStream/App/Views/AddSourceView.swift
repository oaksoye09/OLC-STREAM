import StreamCore
import SwiftUI

struct AddSourceView: View {
    enum Method: String, CaseIterable {
        case playlist = "M3U8"
        case xtream = "Xtream"
        case stalker = "Stalker"
        case plex = "Plex"
        case mediaServer = "Jellyfin"
        case addon = "Eklenti"
        case site = "Site"
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var method: Method

    init(method: Method = .xtream) {
        _method = State(initialValue: method)
    }
    /// Hesap eklenince kategoriler sorulsun mu.
    static let asksKey = "kategoriSor"
    @AppStorage(AddSourceView.asksKey) private var asksCategories = false
    @State private var showsCategories = false
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var showsPassword = false
    @State private var portal = ""
    @State private var mac = "00:1A:79:"
    @State private var showsAdvanced = false
    @AppStorage(SecureDNS.storageKey) private var dns = SecureDNS.system.rawValue
    @AppStorage(SecureDNS.customKey) private var customDNS = ""
    @State private var playlistAddress = ""
    @State private var addonAddress = ""
    @State private var picksFile = false
    @State private var isWorking = false
    @State private var failure: String?
    /// Güvenli bağlantı kurulamadığında, onay verilirse http ile denenecek işlem.
    @State private var unencryptedRetry: Unencrypted?
    @State private var plexPage: WebPage?
    @State private var plexApproval: Task<String, any Error>?

    private struct Unencrypted {
        let run: @MainActor () async throws -> Void
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(tr("Tür"), selection: $method) {
                    ForEach(Method.allCases, id: \.self) { Text($0.shownValue) }
                }
                .pickerStyle(.menu)

                Section {
                    field("tag") { TextField(tr("İsim"), text: $name, prompt: Text(tr("İsim (\(fallbackName))"))) }
                } footer: {
                    Text(tr("İçeriğin yanında bu ad yazar."))
                }

                switch method {
                case .xtream: xtreamFields
                case .playlist: playlistFields
                case .stalker: stalkerFields
                case .plex: plexFields
                case .mediaServer: mediaServerFields
                case .addon: addonFields
                case .site: siteFields
                }

                if method != .plex { advanced }
                if let failure {
                    Text(failure).foregroundStyle(.red)
                }
            }
            .disabled(isWorking)
            .navigationDestination(isPresented: $showsCategories) {
                CategorySettingsView()
                    .navigationBarBackButtonHidden()
                    .toolbar { Button(tr("Bitti")) { dismiss() } }
            }
            .navigationTitle(tr("Kaynak ekle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Vazgeç")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if method != .plex { submitButton }
            }
            .onChange(of: dns) { SecureDNS.apply() }
            .onChange(of: customDNS) { SecureDNS.apply() }
            .picksFile(isPresented: $picksFile) { importFile(.success($0)) }
            .alert(
                tr("Şifresiz bağlanılsın mı?"),
                isPresented: Binding(
                    get: { unencryptedRetry != nil },
                    set: { if !$0 { unencryptedRetry = nil } }),
                presenting: unencryptedRetry
            ) { retry in
                Button(tr("Şifresiz bağlan")) { add(retry.run) }
                Button(tr("Vazgeç"), role: .cancel) {}
            } message: { _ in
                Text(tr("Sunucuyla güvenli bağlantı kurulamadı. Şifresiz bağlantıda hesap bilgilerin aynı ağdaki biri tarafından görülebilir."))
            }
        }
        .interactiveDismissDisabled(isWorking)
        .fullScreenCover(item: $plexPage, onDismiss: { plexApproval?.cancel() }) { page in
            SafariView(url: page.url).ignoresSafeArea()
        }
    }

    private var xtreamFields: some View {
        Section {
            field("server.rack") {
                TextField(tr("Sunucu"), text: $server, prompt: Text("http://sunucu.com:8080"))
                    .keyboardType(.URL)
                    .plainInput()
            }
            field("person") {
                TextField(tr("Kullanıcı adı"), text: $username)
                    .textContentType(.username)
                    .plainInput()
            }
            field("lock") {
                Group {
                    if showsPassword {
                        TextField(tr("Şifre"), text: $password).plainInput()
                    } else {
                        SecureField(tr("Şifre"), text: $password)
                    }
                }
                .textContentType(.password)
                Button(showsPassword ? tr("Şifreyi gizle") : tr("Şifreyi göster"), systemImage: showsPassword ? "eye.slash" : "eye") {
                    showsPassword.toggle()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        } footer: {
            Text(tr("Bu bilgileri yayın sağlayıcın verir. Yalnızca izleme hakkın olan yayınları ekle."))
        }
    }

    private var playlistFields: some View {
        Section {
            field("link") {
                TextField(tr("Liste bağlantısı"), text: $playlistAddress, prompt: Text("https://…/liste.m3u8"))
                    .keyboardType(.URL)
                    .plainInput()
            }
            Button(tr("Dosyadan seç"), systemImage: "folder") { picksFile = true }
        } footer: {
            Text(tr("M3U ve M3U8 listeleri eklenir. Yalnızca izleme hakkın olan yayınları ekle."))
        }
    }

    private var stalkerFields: some View {
        Section {
            field("server.rack") {
                TextField(tr("Sunucu"), text: $portal, prompt: Text("http://sunucu.com:8080/c/"))
                    .keyboardType(.URL)
                    .plainInput()
            }
            field("wifi.router") {
                TextField(tr("MAC adresi"), text: $mac, prompt: Text("00:1A:79:12:34:56"))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
        } footer: {
            Text(tr("Sana tanımlı MAC adresini yayın sağlayıcın verir. Film ve dizilerde her kategorinin en yenileri listelenir. Yalnızca izleme hakkın olan yayınları ekle."))
        }
    }

    private var advanced: some View {
        Section {
            DisclosureGroup(isExpanded: $showsAdvanced) {
                Picker(tr("DNS sunucusu"), selection: $dns) {
                    ForEach(SecureDNS.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
                if dns == SecureDNS.custom.rawValue {
                    TextField(tr("DoH adresi"), text: $customDNS, prompt: Text("https://dns.ornek.com/dns-query"))
                        .keyboardType(.URL)
                        .plainInput()
                    if !customDNS.isEmpty, SecureDNS.customAddress(customDNS) == nil {
                        Text(tr("Bu adres geçersiz, sistem DNS'i kullanılıyor.")).font(.caption).foregroundStyle(.red)
                    }
                }
            } label: {
                Label(tr("Gelişmiş ayarlar"), systemImage: "slider.horizontal.3").foregroundStyle(.primary)
            }
        } footer: {
            if showsAdvanced {
                Text(tr("DNS seçimi bütün hesaplar için geçerlidir. AVPlayer yayınları telefonun kendi DNS'iyle açabilir. Bağlantı sorunu olursa Sistem DNS'ine dön."))
            }
        }
    }

    private var submitButton: some View {
        Button(action: submit) {
            Group {
                if isWorking { ProgressView() } else { Label(tr("Kaynak ekle"), systemImage: "plus") }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .mainButton()
        .disabled(!isComplete || isWorking)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func field(_ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
            content()
        }
    }

    private var plexFields: some View {
        Section {
            Button(tr("Plex ile giriş yap"), systemImage: "person.badge.key", action: signInToPlex)
        } footer: {
            Text(tr("Giriş Plex'in kendi sayfasında yapılır, parolan bu uygulamaya girilmez. Ev ağında ücretsizdir. Ev dışından izlemek için Plex Pass veya Remote Watch Pass gerekir."))
        }
    }

    private var mediaServerFields: some View {
        Section {
            field("server.rack") {
                TextField(tr("Sunucu"), text: $server, prompt: Text("http://192.168.1.10:8096"))
                    .keyboardType(.URL)
                    .plainInput()
            }
            field("person") { TextField(tr("Kullanıcı adı"), text: $username).textContentType(.username).plainInput() }
            field("lock") { SecureField(tr("Şifre"), text: $password).textContentType(.password) }
        } footer: {
            Text(tr("Kendi Jellyfin veya Emby sunucun içindir. Şifren yalnızca giriş için sunucuna gönderilir, telefonda saklanmaz. Ev dışından izlemek için sunucunun dışarıdan ulaşılabilir olması gerekir."))
        }
    }

    private var addonFields: some View {
        Section {
            TextField(tr("Eklenti adresi"), text: $addonAddress, prompt: Text("https://…/manifest.json"))
                .keyboardType(.URL)
                .plainInput()
        } footer: {
            Text(tr("Stremio biçimindeki eklentiler çalışır. Yalnızca liste veren eklentilerde film, eklediğin hesaplarda varsa oradan açılır. Torrent yayınlar açılmaz. Eklenti ne izlediğini görebilir, yalnızca güvendiğin ve izleme hakkın olan içerik sunan eklentileri ekle."))
        }
    }

    private var siteFields: some View {
        Section {
            TextField(tr("Site adresi"), text: $addonAddress, prompt: Text("https://www.hdfilmcehennemi.nl"))
                .keyboardType(.URL)
                .plainInput()
        } footer: {
            Text(tr("Film ve dizi sitelerinin ana sayfası okunur, bağlantılar listede ve kategorilerde görünür. İçerik yalnızca sitede oynar; yayın adresini sitede bulursun. Yalnızca izleme hakkın olan siteleri ekle."))
        }
    }

    private var fallbackName: String {
        switch method {
        case .plex: "Plex"
        case .mediaServer: "Jellyfin"
        case .addon: tr("eklentinin kendi adı")
        case .site: tr("sitenin adı")
        case .xtream, .playlist, .stalker: model.defaultName
        }
    }

    private var isComplete: Bool {
        switch method {
        case .xtream: !server.isEmpty && !username.isEmpty && !password.isEmpty
        case .playlist: !playlistAddress.isEmpty
        case .stalker: !portal.isEmpty && mac.filter(\.isHexDigit).count == 12
        case .plex: false
        case .mediaServer: !server.isEmpty && !username.isEmpty
        case .addon: !addonAddress.isEmpty
        case .site: !addonAddress.isEmpty
        }
    }

    private func submit() {
        switch method {
        case .xtream:
            add {
                let account = try XtreamAccount(server: server, username: username, password: password)
                do {
                    try await model.addAccount(account, name: name)
                } catch let error as SourceError
                    where !server.contains("://") && [.unreachable, .secureConnectionFailed].contains(error)
                {
                    if let plain = account.withoutEncryption {
                        unencryptedRetry = Unencrypted { try await model.addAccount(plain, name: name) }
                    }
                    throw CancellationError()
                }
            }
        case .stalker:
            add {
                let account = try StalkerAccount(portal: portal, mac: mac)
                do {
                    try await model.addStalker(account, name: name)
                } catch let error as SourceError
                    where !portal.contains("://") && [.unreachable, .secureConnectionFailed].contains(error)
                {
                    if let plain = account.withoutEncryption {
                        unencryptedRetry = Unencrypted { try await model.addStalker(plain, name: name) }
                    }
                    throw CancellationError()
                }
            }
        case .playlist:
            add {
                let address = playlistAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(webAddress: address.contains("://") ? address : "https://\(address)") else {
                    throw SourceError.invalidAddress
                }
                try await model.addPlaylist(at: url, name: name)
            }
        case .plex:
            signInToPlex()
        case .mediaServer:
            add {
                guard let address = MediaServerClient.address(server) else { throw SourceError.invalidAddress }
                try await model.addMediaServer(at: address, username: username, password: password, name: name)
            }
        case .addon:
            add {
                guard let url = AddonClient.manifestURL(from: addonAddress) else { throw AddonError.notAnAddon }
                try await model.addAddon(at: url, name: name)
            }
        case .site:
            add {
                guard let url = ScraperSite.address(addonAddress) else { throw SourceError.invalidAddress }
                try await model.addSite(at: url, name: name)
            }
        }
    }

    /// Plex sayfasını açar ve onay gelene ya da kullanıcı sayfayı kapatana kadar bekler.
    private func signInToPlex() {
        add {
            let signIn = model.plexSignIn()
            let pin = try await signIn.requestPin()
            let approval = Task {
                while true {
                    try await Task.sleep(for: .seconds(2))
                    // Tek bir bağlantı hatası girişi bozmaz, sonraki turda yeniden sorulur.
                    if let token = try? await signIn.userToken(for: pin) { return token }
                }
            }
            plexApproval = approval
            plexPage = WebPage(url: signIn.approvalPage(for: pin))
            let token = try await approval.value
            plexPage = nil
            try await model.addPlex(userToken: token, signIn: signIn, name: name)
        }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        add {
            let file = try result.get()
            let hasAccess = file.startAccessingSecurityScopedResource()
            defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: file)
            let fileName = file.deletingPathExtension().lastPathComponent
            try await model.addPlaylistFile(data, name: name.isEmpty ? fileName : name)
        }
    }

    private func add(_ work: @escaping @MainActor () async throws -> Void) {
        failure = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work()
                if asksCategories, [.xtream, .playlist, .stalker].contains(method) { showsCategories = true } else { dismiss() }
            } catch is CancellationError {
                // Kullanıcıya zaten başka bir soru gösteriliyor.
            } catch {
                failure = error.userMessage
            }
        }
    }

}

extension View {
    fileprivate func plainInput() -> some View {
        textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}
