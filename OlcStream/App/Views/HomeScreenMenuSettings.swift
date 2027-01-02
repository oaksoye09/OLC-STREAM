import StreamCore
import SwiftUI

/// Ana ekranda Olc Stream simgesine basılı tutunca çıkan menünün seçimi.
struct HomeScreenMenuSettings: View {
    @State private var chosen = HomeScreenAction.chosen

    var body: some View {
        List {
            Section {
                ForEach(chosen) { Label($0.name, systemImage: $0.symbol) }
                    .onMove { chosen.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { chosen.remove(atOffsets: $0) }
            } header: {
                Text(tr("Menüdekiler"))
            } footer: {
                Text(tr("iPhone en çok dört satır gösterir: listenin başındaki dört seçenek görünür. Sırayı değiştirmek için sağdaki çizgilerden tutup sürükle."))
            }
            let others = HomeScreenAction.allCases.filter { !chosen.contains($0) }
            if !others.isEmpty {
                Section(tr("Eklenebilecekler")) {
                    ForEach(others) { action in
                        Button { chosen.append(action) } label: { Label(action.name, systemImage: "plus.circle") }
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .onChange(of: chosen) {
            UserDefaults.standard.set(chosen.map(\.rawValue), forKey: HomeScreenAction.storageKey)
        }
        .navigationTitle(tr("Simge menüsü"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
