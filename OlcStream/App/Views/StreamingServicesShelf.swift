import StreamCore
import SwiftUI

/// "Uygulamalarım": kullanıcının seçtiği platformların kısayolları.
struct StreamingServices: View {
    @AppStorage("platformlar") private var selection = ""
    @Environment(\.openURL) private var openURL
    @State private var isChoosing = false
    @State private var opened: StreamingService?

    private var chosen: Set<String> {
        Set(selection.split(separator: ",").map(String.init))
    }

    var body: some View {
        RowGroup(title: tr("Uygulamalarım")) {
            ForEach(StreamingService.all.filter { chosen.contains($0.id) }) { service in
                Button { opened = service } label: { RowLabel(title: service.name) }
                    .contextMenu {
                        Button(tr("Kendi uygulamasında aç"), systemImage: "arrow.up.forward.app") { openURL(service.page) }
                    }
            }
            Button { isChoosing = true } label: {
                RowLabel(title: chosen.isEmpty ? tr("Netflix, Disney+, tabii gibi uygulamalarını seç") : tr("Düzenle"))
            }
        }
        .sheet(isPresented: $isChoosing) { chooser }
        .fullScreenCover(item: $opened) { SafariView(url: $0.page).ignoresSafeArea() }
    }

    private var chooser: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(StreamingService.all) { service in
                        Toggle(service.name, isOn: binding(for: service))
                    }
                } footer: {
                    Text(tr("Seçtiklerin Keşfet sekmesinde görünür. Dokununca platformun resmi sitesi burada açılır, hesabına orada giriş yaparsın. Video sitede oynamazsa satıra basılı tutup kendi uygulamasında aç."))
                }
            }
            .navigationTitle(tr("Uygulamalarım"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { isChoosing = false } }
        }
    }

    private func binding(for service: StreamingService) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(service.id) },
            set: { isOn in
                let updated = isOn ? chosen.union([service.id]) : chosen.subtracting([service.id])
                selection = updated.sorted().joined(separator: ",")
            })
    }
}
