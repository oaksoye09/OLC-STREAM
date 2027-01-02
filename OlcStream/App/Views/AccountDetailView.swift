import StreamCore
import SwiftUI

/// Hesap listesindeki satır: ad, sunucu, durum, bitiş tarihi, izleyen cihaz sayısı ve yanıt süresi.
struct SourceRow: View {
    @Environment(AppModel.self) private var model
    let source: Source
    @State private var report: AppModel.AccountReport?
    @State private var failure: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(source.name)
                Text(model.siteURL(of: source)?.absoluteString ?? model.account(of: source)?.server.absoluteString ?? source.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let failure {
                    Text(failure).font(.caption).foregroundStyle(.red)
                } else if let report {
                    details(report)
                }
                if !model.isShown(source) {
                    Text(tr("Listelerde gösterilmiyor")).font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: source.kind.symbol)
        }
        .task {
            guard source.kind == .xtream else { return }
            do {
                report = try await model.accountReport(of: source)
                failure = nil
            } catch is CancellationError {
            } catch {
                failure = error.userMessage
            }
        }
    }

    /// Dar ekranda veya büyük yazıda bilgiler iki satıra bölünür.
    private func details(_ report: AppModel.AccountReport) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                state(report)
                usage(report)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) { state(report) }
                HStack(spacing: 10) { usage(report) }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private func state(_ report: AppModel.AccountReport) -> some View {
        Text(tr("Aktif")).foregroundStyle(.green)
        if let expiry = report.status.expiry {
            detail("calendar", expiry.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(AppLanguage.locale)), tr("Bitiş"))
        }
    }

    @ViewBuilder
    private func usage(_ report: AppModel.AccountReport) -> some View {
        if let devices = report.status.devices { detail("person.2", devices, tr("İzleyen cihaz")) }
        detail("dot.radiowaves.left.and.right", tr("\(report.delay) ms"), tr("Yanıt süresi"))
    }

    private func detail(_ symbol: String, _ text: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(text)")
    }
}

/// Bir hesabın bilgileri, düzenlenmesi ve silinmesi.
struct AccountDetailView: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var userAgent = ""
    @State private var report: AppModel.AccountReport?
    @State private var failure: String?
    @State private var isWorking = false
    @State private var asksRemoval = false

    private var source: Source? { model.sources.first { $0.id == id } }

    var body: some View {
        Form {
            if let source {
                Section {
                    Toggle(tr("Listelerde göster"), isOn: Binding(get: { model.isShown(source) }, set: { model.setShown($0, source) }))
                        .disabled(model.isShown(source) && !model.canHideMore)
                }
                if source.kind == .xtream { information }
                if source.kind == .site, let url = model.siteURL(of: source) {
                    Section {
                        Link(tr("Siteyi aç"), destination: url)
                    }
                }
                Section(tr("Düzenle")) {
                    TextField(tr("İsim"), text: $name)
                    if source.kind == .xtream {
                        TextField(tr("Sunucu"), text: $server).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField(tr("Kullanıcı adı"), text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField(tr("Yeni şifre (değişmediyse boş bırak)"), text: $password)
                        TextField(tr("User-Agent (isteğe bağlı)"), text: $userAgent).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Button(tr("Kaydet")) { save(source) }.disabled(name.isEmpty || isWorking)
                }
                if let failure { Text(failure).foregroundStyle(.red) }
                Section {
                    Button(tr("Kanalları ve bilgileri yenile"), systemImage: "arrow.clockwise") {
                        work {
                            try await loadReport(source)
                            await model.refresh(source)
                        }
                    }
                    .disabled(isWorking)
                    Button(tr("Hesabı sil"), systemImage: "trash", role: .destructive) { asksRemoval = true }
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(source?.name ?? tr("Hesap"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if isWorking { ProgressView() } }
        .confirmationDialog(tr("Bu hesap silinsin mi?"), isPresented: $asksRemoval, titleVisibility: .visible) {
            Button(tr("Sil"), role: .destructive) {
                if let source { model.remove(source) }
                dismiss()
            }
        } message: {
            Text(tr("Bu hesabın favorileri ve izleme geçmişi de silinir."))
        }
        .task {
            guard let source else { return }
            name = source.name
            guard let account = model.account(of: source) else { return }
            server = account.server.absoluteString
            username = account.username
            userAgent = StreamIdentity.ownAgent(for: account.server) ?? ""
            do {
                try await loadReport(source)
            } catch is CancellationError {
            } catch {
                failure = error.userMessage
            }
        }
    }

    private var information: some View {
        Section(tr("Bilgiler")) {
            LabeledContent(tr("Durum")) {
                if report != nil { Text(tr("Aktif")).foregroundStyle(.green) } else { Text(failure == nil ? "Soruluyor…" : tr("Bağlanamadı")) }
            }
            if let report {
                LabeledContent(tr("Bitiş"), value: report.status.expiry?.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: AppLanguage.locale)) ?? tr("Sunucu bildirmiyor"))
                if let devices = report.status.devices { LabeledContent(tr("İzleyen cihaz"), value: devices) }
                LabeledContent(tr("Yanıt süresi"), value: tr("\(report.delay) ms"))
            }
        }
    }

    private func loadReport(_ source: Source) async throws {
        guard source.kind == .xtream else { return }
        report = nil
        report = try await model.accountReport(of: source)
    }

    private func save(_ source: Source) {
        work {
            if let account = model.account(of: source) {
                let changed = try XtreamAccount(
                    server: server, username: username, password: password.isEmpty ? account.password : password)
                if changed != account { try await model.update(source, account: changed) }
                StreamIdentity.setOwnAgent(userAgent, for: changed.server)
            }
            model.rename(source, to: name)
            password = ""
            try await loadReport(source)
        }
    }

    private func work(_ action: @escaping @MainActor () async throws -> Void) {
        failure = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await action() } catch { failure = error.userMessage }
        }
    }
}

extension AccountStatus {
    /// "0 / 1": şu an izleyen ve izin verilen cihaz sayısı.
    fileprivate var devices: String? {
        maxConnections.map { "\(activeConnections ?? 0) / \($0)" }
    }
}

extension Source.Kind {
    fileprivate var symbol: String {
        switch self {
        case .xtream: "tv"
        case .playlistURL, .playlistFile: "list.bullet"
        case .plex, .mediaServer: "play.square.stack"
        case .addon: "puzzlepiece.extension"
        case .stalker: "antenna.radiowaves.left.and.right"
        case .site: "globe"
        }
    }

    fileprivate var title: String {
        switch self {
        case .xtream: tr("Xtream hesabı")
        case .playlistURL: tr("M3U bağlantısı")
        case .playlistFile: tr("M3U dosyası")
        case .plex: tr("Plex sunucusu")
        case .mediaServer: tr("Jellyfin veya Emby sunucusu")
        case .addon: tr("Eklenti")
        case .stalker: tr("Stalker portalı")
        case .site: tr("Film/dizi sitesi")
        }
    }
}
