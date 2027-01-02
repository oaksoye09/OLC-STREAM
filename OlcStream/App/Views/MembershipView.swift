import StreamCore
import SwiftUI

/// Mail ve parolayla üyelik, maile gelen kodla onay.
struct MembershipView: View {
    private enum Step: String, CaseIterable {
        case signIn = "Giriş yap"
        case signUp = "Kaydol"
        case code
        case recovery
    }

    private static let minimumPasswordLength = 8

    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(WeatherModel.self) private var weather
    @Environment(Notifier.self) private var notifier
    @State private var step = Step.signIn
    @State private var address = ""
    @State private var password = ""
    @State private var repeatedPassword = ""
    @State private var code = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var asksToDelete = false
    private let account = AccountSync.shared

    var body: some View {
        Form {
            if let email = account.email {
                member(email)
            } else {
                switch step {
                case .signIn, .signUp: entry
                case .code: confirmation
                case .recovery: recovery
                }
            }
            if isWorking { ProgressView().frame(maxWidth: .infinity) }
            if let message { Text(message) }
        }
        .disabled(isWorking)
        .navigationTitle(tr("Üyelik"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Üye

    @ViewBuilder
    private func member(_ email: String) -> some View {
        Section {
            LabeledContent(tr("Mail"), value: email)
            LabeledContent(tr("Son eşitleme"), value: account.lastDate?.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale)) ?? tr("Henüz yok"))
            if let problem = account.problem { Text(problem).foregroundStyle(.red) }
            Button(tr("Şimdi eşitle"), systemImage: "arrow.triangle.2.circlepath") { Task { await sync() } }.disabled(account.isRunning)
        } footer: {
            Text(tr("Hesapların, favorilerin, izlediklerin ve ayarların bu üyelikle açılan bütün telefonlarda aynı kalır. Uygulamayı açınca ve çıkınca kendiliğinden eşitlenir."))
        }
        Section {
            Button(tr("Çıkış yap")) { account.signOut() }
        } footer: {
            Text(tr("Telefondakiler silinmez, yalnızca eşitleme durur."))
        }
        Section {
            Button(tr("Üyeliği sil"), role: .destructive) { asksToDelete = true }
                .confirmationDialog(tr("Üyeliğin ve sunucudaki kopyan silinsin mi?"), isPresented: $asksToDelete, titleVisibility: .visible) {
                    Button(tr("Üyeliği sil"), role: .destructive) { run { try await account.deleteAccount() } }
                } message: {
                    Text(tr("Geri alınamaz. Bu telefondakiler kalır."))
                }
        }
    }

    // MARK: - Giriş ve kayıt

    private var email: String { AccountSync.cleaned(address) }
    private var hasEmail: Bool { email.contains("@") && email.contains(".") && !email.contains(" ") }

    @ViewBuilder
    private var entry: some View {
        Section {
            Picker("", selection: $step) {
                ForEach([Step.signIn, .signUp], id: \.self) { Text($0.shownValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        Section {
            TextField(tr("Mail adresin"), text: $address)
                .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField(tr("Parola"), text: $password).textContentType(step == .signUp ? .newPassword : .password)
            if step == .signUp {
                SecureField(tr("Parola tekrar"), text: $repeatedPassword).textContentType(.newPassword)
                Button(tr("Kod gönder"), systemImage: "envelope", action: signUp).disabled(!hasEmail || passwordProblem != nil)
                if let passwordProblem { Text(passwordProblem).font(.footnote).foregroundStyle(.secondary) }
            } else {
                Button(tr("Giriş yap"), systemImage: "person.crop.circle.badge.checkmark", action: signIn).disabled(!hasEmail || password.isEmpty)
            }
        } footer: {
            Text(
                step == .signUp
                    ? tr("Maile 6 haneli bir kod gelir. Bilgilerin telefonda parolanla şifrelenip gönderilir, sunucuda okunamaz.")
                    : tr("Bu telefondakiler silinmez, üyeliğindekilerle birleşir. Ayarlar üyeliğindeki gibi olur."))
        }
        if step == .signIn {
            Section { Button(tr("Parolamı unuttum"), action: requestRecovery).disabled(!hasEmail) }
        }
    }

    private var passwordProblem: String? {
        if password.count < Self.minimumPasswordLength { return tr("Parola en az \(Self.minimumPasswordLength) karakter olmalı (şu an \(password.count)).") }
        return password == repeatedPassword ? nil : tr("İki kutuya aynı parolayı yaz.")
    }

    private var codeField: some View {
        TextField(tr("6 haneli kod"), text: $code)
            .textContentType(.oneTimeCode).keyboardType(.numberPad).font(.title2.monospacedDigit())
            .onChange(of: code) { code = String(code.filter(\.isNumber).prefix(6)) }
    }

    private var confirmation: some View {
        Section {
            codeField
            Button(tr("Onayla"), systemImage: "checkmark", action: confirm).disabled(code.count != 6)
            Button(tr("Kodu yeniden gönder")) {
                run {
                    try await account.resendCode(email: email)
                    message = tr("Yeni kod gönderildi.")
                }
            }
            Button(tr("Geri dön")) { step = .signUp }
        } footer: {
            Text(tr("\(email) adresine gelen kodu yaz. Gelmediyse gereksiz (spam) klasörüne bak. Bu mail zaten kayıtlıysa kod gelmez, geri dönüp giriş yap."))
        }
    }

    private var recovery: some View {
        Section {
            codeField
            SecureField(tr("Yeni parola"), text: $password).textContentType(.newPassword)
            SecureField(tr("Yeni parola tekrar"), text: $repeatedPassword).textContentType(.newPassword)
            Button(tr("Parolayı değiştir"), systemImage: "checkmark", action: recover).disabled(code.count != 6 || passwordProblem != nil)
            if let passwordProblem { Text(passwordProblem).font(.footnote).foregroundStyle(.secondary) }
            Button(tr("Geri dön")) { step = .signIn }
        } footer: {
            Text(tr("\(email) adresine gelen kodu yaz. Sunucudaki kopya eski parolanla şifreli olduğu için açılamaz: yerine bu telefondakiler konur. Hesapların başka bir telefondaysa bunu o telefonda yap."))
        }
    }

    // MARK: - İşler

    private func signUp() {
        run {
            try await account.signUp(email: email, password: password)
            code = ""
            step = .code
        }
    }

    private func confirm() {
        run {
            try await account.confirm(code: code, email: email)
            await finish()
        }
    }

    private func signIn() {
        run {
            try await account.signIn(email: email, password: password)
            await finish()
        }
    }

    private func requestRecovery() {
        run {
            try await account.requestRecovery(email: email)
            (code, password, repeatedPassword) = ("", "", "")
            step = .recovery
        }
    }

    private func recover() {
        run {
            try await account.recover(code: code, email: email, newPassword: password)
            await finish()
        }
    }

    private func finish() async {
        (code, password, repeatedPassword) = ("", "", "")
        step = .signIn
        await sync()
    }

    private func sync() async {
        await account.sync(model) {
            radio.reloadFavorites()
            weather.reloadPlace()
            Task { await notifier.reload() }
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
