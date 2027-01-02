import StreamCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Şifreli yedeği Dosyalar üzerinden kaydeder ve geri yükler. Kullanıcı iCloud Drive'ı seçebilir,
/// bunun için uygulamanın iCloud yetkisi gerekmez.
struct BackupView: View {
    private static let minimumPasswordLength = 8

    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(WeatherModel.self) private var weather
    @Environment(Notifier.self) private var notifier
    @Environment(AutoBackup.self) private var autoBackup
    @AppStorage("otomatikYedekIstegi") private var keepsUpdated = true
    @State private var password = ""
    @State private var repeatedPassword = ""
    @State private var exported: BackupFile?
    @State private var showsExporter = false
    @State private var showsImporter = false
    @State private var imported: Data?
    /// Uygulamanın Dosyalar'daki klasörüne konan yedekler.
    @State private var found: [URL] = []
    @State private var restorePassword = ""
    @State private var isWorking = false
    @State private var message: String?

    /// `imported`, Dosyalar'dan uygulamaya gönderilen yedektir.
    init(imported: Data? = nil) {
        _imported = State(initialValue: imported)
    }

    var body: some View {
        Form {
            Section {
                NavigationLink { PCloudView() } label: {
                    LabeledContent { Text(PCloudBackup.shared.status) } label: { Label("pCloud", systemImage: "cloud") }
                }
                if cloud.isAutomatic {
                    Button(tr("pCloud'a yedekle"), systemImage: "arrow.up.circle") {
                        run {
                            try await cloud.backUpNow(model)
                            message = tr("Yedek kaydedildi.")
                        }
                    }
                }
            } footer: {
                Text(tr("Yedeğin kendi pCloud hesabına gider, başka telefonda da oradan geri yüklenir."))
            }
            if let fileName = autoBackup.fileName {
                Section(tr("Otomatik yedek açık")) {
                    LabeledContent(tr("Dosya"), value: fileName)
                    if let date = autoBackup.lastDate {
                        LabeledContent(tr("Son yedek"), value: date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale)))
                    }
                    if autoBackup.hasFailed {
                        Text(tr("Son yedek yazılamadı. Dosya silinmiş veya taşınmış olabilir. Aşağıdan yeniden yedek al."))
                            .foregroundStyle(.red)
                    }
                    Button(tr("Otomatik yedeği kapat"), role: .destructive) { autoBackup.turnOff() }
                }
            }
            Section {
                SecureField(tr("Yedek parolası"), text: $password)
                SecureField(tr("Parola tekrar"), text: $repeatedPassword)
                // pCloud bağlıyken yedek oraya da gider, "Yedek al" yalnızca Dosyalar'ı açınca karışıyordu.
                if offersCloud {
                    Button(tr("pCloud'a yedekle"), systemImage: "arrow.up.circle", action: backUpToCloud)
                        .disabled(passwordProblem != nil)
                }
                Button(tr("Dosyalar'a kaydet"), systemImage: "folder", action: export)
                    .disabled(passwordProblem != nil)
                Toggle(tr("Otomatik güncel tut"), isOn: $keepsUpdated)
                if let passwordProblem { Text(passwordProblem).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text(tr("Yedek al"))
            } footer: {
                if offersCloud { Text(tr("pCloud'a yedeklersen yedek bundan sonra orada kendiliğinden yenilenir. Yer seçmen gerekmez.")) }
                Text(tr("Hesapların, favorilerin, izlediklerin ve bütün ayarların şifrelenir. Kaydederken iCloud Drive'ı seç. Otomatik güncel tutulursa uygulamadan çıktıkça aynı dosya yenilenir. Parola en az 8 karakter olmalı. Unutursan yedek açılamaz."))
            }
            Section {
                Button(tr("Yedek dosyası seç"), systemImage: "folder") { showsImporter = true }
                ForEach(found, id: \.self) { file in
                    Button(file.lastPathComponent, systemImage: "doc") { read(file) }
                }
                if imported != nil {
                    Label(tr("Yedek seçildi, parolasını yaz"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    SecureField(tr("Yedeğin parolası"), text: $restorePassword)
                    Button(tr("Geri yükle"), systemImage: "arrow.down.circle", action: restore)
                        .disabled(restorePassword.isEmpty)
                }
            } header: {
                Text(tr("Geri yükle"))
            } footer: {
                Text(tr("Yedektekiler eklenir, telefondaki hesapların silinmez. Ayarlar yedekteki gibi olur. Dosyayı seçemezsen Dosyalar uygulamasında iPhone'umda > \(appName) klasörüne taşı, burada görünür."))
            }
            if isWorking { ProgressView().frame(maxWidth: .infinity) }
            if let message { Text(message) }
        }
        .disabled(isWorking)
        .navigationTitle(tr("Yedek"))
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showsExporter, document: exported, contentType: .data,
            defaultFilename: "\(appName) \(Date.now.formatted(.iso8601.year().month().day())).olcyedek"
        ) { result in
            exported = nil
            switch result {
            case .success(let file):
                finish(file)
            case .failure:
                message = tr("Yedek kaydedilemedi.")
            }
        }
        .picksFile(isPresented: $showsImporter) { read($0) }
        .onAppear { found = BackupFolder.files() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            found = BackupFolder.files()
        }
    }

    private func read(_ file: URL) {
        imported = BackupFolder.read(file)
        message = imported == nil ? tr("Dosya okunamadı.") : nil
    }

    /// Düğme neden kapalı.
    private var passwordProblem: String? {
        if password.count < Self.minimumPasswordLength {
            return tr("Önce en az \(Self.minimumPasswordLength) karakterlik bir parola yaz (şu an \(password.count)).")
        }
        return password == repeatedPassword ? nil : tr("İki kutuya aynı parolayı yaz.")
    }

    private var cloud: PCloudBackup { .shared }
    /// Bağlı ama parolası henüz verilmemiş.
    private var offersCloud: Bool { cloud.isConnected && !cloud.isAutomatic }

    private func backUpToCloud() {
        let chosenPassword = password
        run {
            try await cloud.turnOn(password: chosenPassword, model: model)
            password = ""
            repeatedPassword = ""
            message = tr("Yedek kaydedildi, bundan sonra kendiliğinden yenilenecek.")
        }
    }

    private func export() {
        run {
            exported = BackupFile(data: try await BackupCipher.seal(model.makeBackup(), password: password))
            showsExporter = true
        }
    }

    private func finish(_ file: URL) {
        let password = password
        self.password = ""
        repeatedPassword = ""
        run {
            message = tr("Yedek kaydedildi.")
            guard keepsUpdated else { return }
            await autoBackup.turnOn(file: file, password: password, model: model)
            message = autoBackup.fileName == nil
                ? tr("Yedek kaydedildi, ama bu yer otomatik yenilemeye izin vermiyor. iCloud Drive'ı seçebilir veya elle yedek alabilirsin.")
                : tr("Yedek kaydedildi, bundan sonra kendiliğinden yenilenecek.")
        }
    }

    private func restore() {
        guard let imported else { return }
        run {
            try model.restore(try await BackupCipher.open(imported, password: restorePassword))
            radio.reloadFavorites()
            weather.reloadPlace()
            Task { await notifier.reload() }
            self.imported = nil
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

private struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.data]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
