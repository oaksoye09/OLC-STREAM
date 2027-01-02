import StreamCore
import SwiftUI

/// Oynatma ayarlarında kullanıcının kendi yayın akışı adresleri.
struct CustomGuideSection: View {
    @State private var guide = CustomGuide.shared
    @State private var text = ""
    @State private var problem: String?
    @AppStorage(CustomGuide.hoursKey) private var hours = CustomGuide.defaultHours

    var body: some View {
        Section {
            NavigationLink { GuideCountryPage() } label: { Text(tr("Ülke seç")) }
            ForEach(guide.addresses, id: \.self) { address in
                row(address)
                    .swipeActions(edge: .leading) {
                        if address != guide.addresses.first {
                            Button(tr("Yukarı al"), systemImage: "arrow.up") { guide.moveUp(address) }
                        }
                    }
            }
            .onDelete { guide.remove(at: $0) }
            TextField(tr("Adres ekle (XMLTV)"), text: $text)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit(save)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(tr("Ekle ve indir"), action: save).disabled(guide.isLoading)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote) }
            if !guide.addresses.isEmpty {
                RefreshPicker(title: tr("Yenileme sıklığı"), hours: $hours)
                Button(tr("Şimdi yenile")) { Task { await guide.refresh() } }.disabled(guide.isLoading)
            }
            if guide.isLoading {
                HStack {
                    Text(tr("İndiriliyor"))
                    Spacer()
                    ProgressView()
                }
            }
        } header: {
            Text(tr("Kendi yayın akışların"))
        } footer: {
            Text(tr("XMLTV (EPG) adreslerini buraya ekle, .xml ve .xml.gz çalışır. Hesabının akış vermediği kanallarda üstteki adresten başlanır, kanallar adlarından eşleşir. Silmek için sola, yukarı almak için sağa kaydır."))
        }
    }

    /// Adreste parola bulunabildiği için yalnızca sunucunun adı ve dosya görünür.
    private func row(_ address: String) -> some View {
        let url = URL(string: address)
        return VStack(alignment: .leading, spacing: 3) {
            Text(GuideCountry.of(address).map { "\($0.symbol) \($0.name)" } ?? url?.host ?? tr("Adres")).lineLimit(1)
            if let file = url?.lastPathComponent, file.count > 1 { Text(file).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            if let failure = guide.failures[address] {
                Text(failure).font(.caption).foregroundStyle(.red)
            } else if let count = guide.channelCounts[address] {
                Text(tr("\(count) kanal")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        // Klavyedeki "Bitti" boş alanda da çalışır, o zaman uyarı çıkmaz.
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        problem = nil
        guard !address.isEmpty else { return }
        // İndirme sürerken ikinci dokunuş aynı adresi yeniden eklemesin.
        text = ""
        Task {
            problem = await guide.add(address)
            // Kabul edilmeyen adres düzeltilsin diye geri gelir.
            if !guide.addresses.contains(address), text.isEmpty { text = address }
        }
    }
}
