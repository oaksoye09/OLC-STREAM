import AuthenticationServices
import StreamCore
import SwiftUI

/// pCloud hesabına bağlanma, otomatik yedek ve oradan geri yükleme.
struct PCloudView: View {
    private static let minimumPasswordLength = 8

    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(WeatherModel.self) private var weather
    @Environment(Notifier.self) private var notifier
    @Environment(\.webAuthenticationSession) private var signIn
    @State private var password = ""
    @State private var repeatedPassword = ""
    @State private var chosen: PCloudFile?
    @State private var restorePassword = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var asksToDisconnect = false

    private var cloud: PCloudBackup { .shared }

    var body: some View {
        Form {
            if cloud.isConnected {
                account
                automatic
                backups
            } else {
                connection
            }
            if isWorking { ProgressView().frame(maxWidth: .infinity) }
            if let message { Text(message) }
        }
        .disabled(isWorking)
        .navigationTitle("pCloud")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard cloud.isConnected else { return }
            do { try await cloud.refresh() } catch is CancellationError {} catch { message = error.userMessage }
        }
    }

    private var connection: some View {
        Section {
            Button(tr("pCloud'a bağlan"), systemImage: "link", action: connect)
        } footer: {
            Text(tr("pCloud'un kendi sayfası açılır, girişi orada yaparsın. Parolan bu uygulamaya gelmez. Yedekler pCloud'da Olc Stream klasörüne konur, başka dosyalarına dokunulmaz."))
        }
    }

    private var account: some View {
        Section {
            LabeledContent(tr("Hesap"), value: cloud.email ?? "pCloud")
            Button(tr("Bağlantıyı kes"), role: .destructive) { asksToDisconnect = true }
                .confirmationDialog(tr("pCloud bağlantısı kesilsin mi?"), isPresented: $asksToDisconnect, titleVisibility: .visible) {
                    Button(tr("Bağlantıyı kes"), role: .destructive) {
                        cloud.disconnect()
                        chosen = nil
                        message = nil
                    }
                } message: {
                    Text(tr("Otomatik yedek kapanır. pCloud'daki yedeklerin kalır."))
                }
        }
    }

    @ViewBuilder private var automatic: some View {
        if cloud.isAutomatic {
            Section {
                if let date = cloud.lastDate { LabeledContent(tr("Son yedek"), value: Self.text(date)) }
                if let problem = cloud.problem { Text(problem).foregroundStyle(.red) }
                Button(tr("Şimdi yedekle"), systemImage: "arrow.up.circle") {
                    run {
                        try await cloud.backUpNow(model)
                        message = tr("Yedek kaydedildi.")
                    }
                }
                Button(tr("Otomatik yedeği kapat"), role: .destructive) { cloud.turnOff() }
            } header: {
                Text(tr("Otomatik yedek açık"))
            } footer: {
                Text(tr("Bir şey değiştikçe, uygulamadan çıkınca yedek kendiliğinden yenilenir. Her güne bir dosya tutulur, son \(CloudBackupName.kept) yedek kalır."))
            }
        } else {
            Section {
                SecureField(tr("Yedek parolası"), text: $password)
                SecureField(tr("Parola tekrar"), text: $repeatedPassword)
                Button(tr("Otomatik yedeği aç"), systemImage: "arrow.up.circle", action: turnOn)
                    .disabled(passwordProblem != nil)
                if let passwordProblem { Text(passwordProblem).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text(tr("Otomatik yedek"))
            } footer: {
                Text(tr("Yedek bu parolayla şifrelenir, pCloud içindekileri göremez. Parolayı unutursan yedek açılamaz."))
            }
        }
    }

    private var backups: some View {
        Section {
            if cloud.files.isEmpty { Text(tr("Henüz yedek yok.")).foregroundStyle(.secondary) }
            ForEach(cloud.files) { file in
                Button { chosen = chosen == file ? nil : file } label: {
                    LabeledContent {
                        if chosen == file { Image(systemName: "checkmark").foregroundStyle(.green) }
                    } label: {
                        Text(file.modified.map(Self.text) ?? file.name)
                    }
                    .contentShape(.rect)
                }
                .foregroundStyle(.primary)
            }
            if let chosen {
                SecureField(tr("Yedeğin parolası"), text: $restorePassword)
                Button(tr("Geri yükle"), systemImage: "arrow.down.circle") { restore(chosen) }
                    .disabled(restorePassword.isEmpty)
            }
        } header: {
            Text(tr("Yedekten dön"))
        } footer: {
            Text(tr("Bir yedeğe dokun, parolasını yaz. Yedektekiler eklenir, telefondaki hesapların silinmez. Ayarlar yedekteki gibi olur."))
        }
    }

    private static func text(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale))
    }

    /// Düğme neden kapalı.
    private var passwordProblem: String? {
        if password.count < Self.minimumPasswordLength {
            return tr("Önce en az \(Self.minimumPasswordLength) karakterlik bir parola yaz (şu an \(password.count)).")
        }
        return password == repeatedPassword ? nil : tr("İki kutuya aynı parolayı yaz.")
    }

    private func connect() {
        let state = UUID().uuidString
        guard let page = PCloudBackup.page(state: state) else { return }
        run {
            do {
                let answer = try await signIn.authenticate(using: page, callbackURLScheme: "olcstream")
                try await cloud.connect(with: answer, state: state)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Sayfayı kullanıcı kapattı.
            }
        }
    }

    private func turnOn() {
        let chosenPassword = password
        run {
            try await cloud.turnOn(password: chosenPassword, model: model)
            password = ""
            repeatedPassword = ""
            message = tr("Yedek kaydedildi, bundan sonra kendiliğinden yenilenecek.")
        }
    }

    private func restore(_ file: PCloudFile) {
        run {
            let data = try await cloud.download(file)
            try model.restore(try await BackupCipher.open(data, password: restorePassword))
            radio.reloadFavorites()
            weather.reloadPlace()
            Task { await notifier.reload() }
            chosen = nil
            restorePassword = ""
            message = tr("Yedek geri yüklendi.")
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        message = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await work() } catch { message = error.userMessage }
        }
    }
}
