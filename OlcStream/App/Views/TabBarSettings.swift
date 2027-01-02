import StreamCore
import SwiftUI

/// Alttaki sekmeleri sıralama, gösterme ve gizleme.
struct TabBarSettings: View {
    @AppStorage(MainTab.storageKey) private var saved = ""

    var body: some View {
        let shown = MainTab.tabs(from: saved)
        List {
            Section {
                ForEach(shown) { tab in row(tab, shown: shown) }
                    .onMove { from, to in
                        var tabs = shown
                        tabs.move(fromOffsets: from, toOffset: to)
                        saved = MainTab.save(tabs)
                    }
            } header: {
                Text(tr("Çubukta"))
            } footer: {
                Text(tr("Sağdaki çizgilerden tutup sırala. Çubuğa en çok \(MainTab.limit) sekme sığar. Ana sayfa gizlenemez, Ayarlar oradan açılır."))
            }
            let hidden = MainTab.allCases.filter { !shown.contains($0) }
            if !hidden.isEmpty {
                Section(tr("Gizli")) {
                    ForEach(hidden) { tab in row(tab, shown: shown) }
                }
            }
            Section {
                Button(tr("İlk haline dön")) { saved = "" }.disabled(shown == MainTab.standard)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(tr("Sekme çubuğu"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ tab: MainTab, shown: [MainTab]) -> some View {
        Toggle(isOn: Binding(get: { shown.contains(tab) }, set: { show(tab, $0, shown: shown) })) {
            Label(tab.title, systemImage: tab.symbol)
        }
        .disabled(tab == .home || (!shown.contains(tab) && shown.count >= MainTab.limit))
    }

    private func show(_ tab: MainTab, _ isShown: Bool, shown: [MainTab]) {
        withAnimation { saved = MainTab.save(isShown ? shown + [tab] : shown.filter { $0 != tab }) }
    }
}
