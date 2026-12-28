import StreamCore
import SwiftUI

/// Kurulu eklentiler: adresle kurma, açma kapama, sıralama, yenileme ve silme.
struct AddonsView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var isInstalling = false
    @State private var failure: String?
    @State private var installed: String?

    private var addons: [Source] { model.sources.filter { $0.kind == .addon } }

    var body: some View {
        List {
            Section {
                TextField("Eklenti adresi", text: $address, prompt: Text("https://…/manifest.json"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(action: install) {
                    HStack {
                        Text("Eklentiyi kur")
                        if isInstalling {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(address.isEmpty || isInstalling)
                // Kopyalanan adresi tek dokunuşla kurar, iPhone ayrıca izin sormaz.
                PasteButton(payloadType: String.self) { texts in
                    guard let text = texts.first else { return }
                    Task { @MainActor in
                        address = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        install()
                    }
                }
                .disabled(isInstalling)
                if let failure { Text(failure).foregroundStyle(.red) }
                if let installed { Label("\(installed) kuruldu", systemImage: "checkmark.circle") }
            } footer: {
                Text("Adresi kopyalayıp Yapıştır'a dokunursan eklenti hemen kurulur. Stremio biçimindeki, listesi olan eklentiler çalışır. Yayın vermeyen eklentide film, eklediğin hesaplarda varsa oradan açılır. Yalnızca güvendiğin ve izleme hakkın olan içerik sunan eklentileri kur.")
            }
            PublicDomainSection()
            Section("Kurulu eklentiler") {
                if addons.isEmpty { Text("Henüz kurulu eklenti yok").foregroundStyle(.secondary) }
                ForEach(addons) { addon in
                    AddonCard(source: addon, isFirst: addon == addons.first, isLast: addon == addons.last)
                }
            }
        }
        .navigationTitle("Eklentiler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func install() {
        failure = nil
        installed = nil
        isInstalling = true
        Task {
            defer { isInstalling = false }
            do {
                guard let url = AddonClient.manifestURL(from: address) else { throw AddonError.notAnAddon }
                try await model.addAddon(at: url, name: "")
                address = ""
                installed = addons.last?.name
            } catch {
                failure = error.userMessage
            }
        }
    }
}

/// Uygulamayla gelen telifsiz sinema arşivi: açma kapama, silme ve geri ekleme.
private struct PublicDomainSection: View {
    @Environment(AppModel.self) private var model

    private var source: Source? { model.sources.first { $0.kind == .publicDomain } }

    var body: some View {
        Section {
            if let source {
                let isShown = model.isShown(source)
                Toggle(isOn: Binding(get: { isShown }, set: { model.setShown($0, source) })) {
                    Label(source.name, systemImage: "film.stack")
                }
                .disabled(isShown && !model.canHideMore)
                Button("Sil", systemImage: "trash", role: .destructive) { model.remove(source) }
            } else {
                Button("\(PublicDomainCinema.name) ekle", systemImage: "plus") { model.addPublicDomain() }
            }
            Link("Kaynak: Archive Watch", destination: PublicDomainCinema.website)
        } header: {
            Text("Hazır eklenti")
        } footer: {
            Text("Internet Archive'daki eski filmler, hesap istemez. Yalnızca ABD'de telif süresi yaşından dolayı dolmuş veya telifsiz olduğu ayrıca bilinen filmler listelenir. Başka ülkelerde koruma sürüyor olabilir. Çoğu sessiz veya İngilizce.")
        }
    }
}

private struct AddonCard: View {
    @Environment(AppModel.self) private var model
    let source: Source
    let isFirst: Bool
    let isLast: Bool
    @State private var details: AddonDetails?
    @State private var failure: String?
    @State private var isRefreshing = false
    @State private var asksRemoval = false

    private var isShown: Bool { model.isShown(source) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { isShown }, set: { model.setShown($0, source) })) {
                HStack(spacing: 12) {
                    AsyncImage(url: details?.logo) { $0.resizable().scaledToFit() } placeholder: {
                        Image(systemName: "puzzlepiece.extension").foregroundStyle(.tint)
                    }
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill))
                    .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name).font(.headline)
                        if let version = details?.version {
                            Text("Sürüm \(version)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .disabled(isShown && !model.canHideMore)
            if let details {
                Text(summary(details)).font(.caption).foregroundStyle(.secondary)
                if let text = details.text { Text(text).font(.subheadline).foregroundStyle(.secondary) }
            }
            if let failure { Text(failure).font(.caption).foregroundStyle(.red) }
            HStack(spacing: 28) {
                Spacer()
                Button("Yukarı taşı", systemImage: "arrow.up") { model.moveAddon(source, up: true) }.disabled(isFirst)
                Button("Aşağı taşı", systemImage: "arrow.down") { model.moveAddon(source, up: false) }.disabled(isLast)
                if isRefreshing {
                    ProgressView()
                } else {
                    Button("Yenile", systemImage: "arrow.clockwise", action: refresh)
                }
                Button("Sil", systemImage: "trash", role: .destructive) { asksRemoval = true }.foregroundStyle(.red)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
        .confirmationDialog("\(source.name) silinsin mi?", isPresented: $asksRemoval, titleVisibility: .visible) {
            Button("Sil", role: .destructive) { model.remove(source) }
        } message: {
            Text("Bu eklentiden eklediğin favoriler ve izleme geçmişi de silinir.")
        }
        .task { await loadDetails(renewing: false) }
    }

    private func summary(_ details: AddonDetails) -> String {
        [
            isShown ? "Açık" : "Kapalı", "\(details.catalogCount) liste",
            details.hasStreams ? "yayın verir" : "yalnızca liste",
        ].joined(separator: " · ")
    }

    private func refresh() {
        isRefreshing = true
        Task {
            await loadDetails(renewing: true)
            await model.refresh(source)
            isRefreshing = false
        }
    }

    private func loadDetails(renewing: Bool) async {
        do {
            details = try await model.addonDetails(of: source, renewing: renewing)
            failure = nil
        } catch is CancellationError {
        } catch {
            failure = error.userMessage
        }
    }
}
