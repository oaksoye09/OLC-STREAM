import SwiftUI

/// Oynatma ayarlarında kendi yayın akışı adresi.
struct CustomGuideSection: View {
    @State private var guide = CustomGuide.shared
    @State private var text = CustomGuide.shared.address
    @AppStorage(CustomGuide.hoursKey) private var hours = CustomGuide.defaultHours

    var body: some View {
        Section {
            TextField("Adres (XMLTV)", text: $text)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit(save)
            if text.trimmingCharacters(in: .whitespacesAndNewlines) != guide.address {
                Button(text.isEmpty ? "Adresi kaldır" : "Kaydet ve indir", action: save)
            } else if !guide.address.isEmpty {
                Picker("Yenileme sıklığı", selection: $hours) {
                    ForEach([6, 12], id: \.self) { Text("\($0) saatte bir").tag($0) }
                    Text("Günde bir").tag(24)
                }
                Button("Şimdi yenile") { Task { await guide.refresh() } }.disabled(guide.isLoading)
            }
            if guide.isLoading {
                HStack {
                    Text("İndiriliyor")
                    Spacer()
                    ProgressView()
                }
            } else if let failure = guide.failure {
                Label(failure, systemImage: "exclamationmark.triangle").font(.footnote)
            } else if let count = guide.channelCount {
                LabeledContent("Kanal sayısı", value: count, format: .number)
            }
        } header: {
            Text("Kendi yayın akışın")
        } footer: {
            Text("Elinde bir XMLTV (EPG) adresi varsa buraya yapıştır. Hesabının akış vermediği kanallarda kullanılır, kanallar adlarından eşleşir.")
        }
    }

    private func save() {
        Task { await guide.use(text) }
    }
}
