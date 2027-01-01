import StreamCore
import SwiftUI

/// Ana sayfadaki satırları sıralama, gizleme ve kategori ekleme.
struct HomeSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(HomeRow.storageKey) private var savedRows = ""
    @AppStorage(HomeRow.hiddenKey) private var savedHidden = ""

    var body: some View {
        let rows = HomeRow.rows(from: savedRows)
        List {
            Section {
                ForEach(rows) { row in
                    Toggle(title(of: row), isOn: Binding(get: { !hidden.contains(row.id) }, set: { show(row, $0) }))
                        .deleteDisabled(!isCategory(row))
                }
                .onMove { from, to in
                    var moved = rows
                    moved.move(fromOffsets: from, toOffset: to)
                    savedRows = HomeRow.save(moved.map(\.id))
                }
                .onDelete { offsets in
                    var left = rows
                    left.remove(atOffsets: offsets)
                    savedRows = HomeRow.save(left.map(\.id))
                }
            } footer: {
                Text("Sağdaki çizgilerden tutup sırala. İçeriği olmayan satır ana sayfada görünmez.")
            }
            Section("Ana sayfaya kategori ekle") {
                ForEach(MediaKind.allCases, id: \.self) { kind in
                    NavigationLink { HomeCategoryPicker(kind: kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                }
            }
            Section {
                Button("İlk haline dön") {
                    savedRows = ""
                    savedHidden = ""
                }
                .disabled(savedRows.isEmpty && savedHidden.isEmpty)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Ana sayfa")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var hidden: Set<String> { HomeRow.hidden(from: savedHidden) }

    private func show(_ row: HomeRow, _ isShown: Bool) {
        var ids = hidden
        if isShown { ids.remove(row.id) } else { ids.insert(row.id) }
        savedHidden = HomeRow.save(ids.sorted())
    }

    private func isCategory(_ row: HomeRow) -> Bool {
        if case .category = row { true } else { false }
    }

    private func title(of row: HomeRow) -> String {
        switch row {
        case .standard(let row): row.title
        case .category(let kind, let id):
            model.catalog(of: kind)?.sections.first { $0.id == id }?.category.name ?? "Bulunamayan kategori"
        }
    }
}

private struct HomeCategoryPicker: View {
    @Environment(AppModel.self) private var model
    @AppStorage(HomeRow.storageKey) private var savedRows = ""
    @State private var search = ""
    let kind: MediaKind

    var body: some View {
        let rows = HomeRow.rows(from: savedRows)
        let sections = model.catalog(of: kind)?.sections ?? []
        List(sections.filter { search.isEmpty || $0.category.name.localizedStandardContains(search) }) { section in
            let row = HomeRow.category(kind, section.id)
            let isAdded = rows.contains(row)
            Button {
                savedRows = HomeRow.save((isAdded ? rows.filter { $0 != row } : rows + [row]).map(\.id))
            } label: {
                HStack {
                    Text(section.category.shownName).foregroundStyle(Color.primary)
                    Spacer()
                    if isAdded { Image(systemName: "checkmark").accessibilityLabel("Ana sayfada") }
                }
            }
        }
        .searchable(text: $search, prompt: "Kategori ara")
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(kind) }
    }
}
