import StreamCore
import SwiftUI

/// Kullanıcının kendi sırasını verdiği listeler. Ham değer kayıt anahtarının parçasıdır.
enum ListLevel: String {
    /// Film ve dizide türler, canlıda ana kategoriler.
    case groups
    /// Hesabın kendi kategorileri.
    case categories
}

/// Türleri ve kategorileri sürükleyerek veya tek dokunuşla en üste, en alta taşıma ekranı.
struct ArrangeView: View {
    struct Row: Identifiable {
        let id: String
        let name: String
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: MediaKind
    @State private var groups: [Row]
    @State private var categories: [Row]

    init(kind: MediaKind, catalog: Catalog, model: AppModel) {
        self.kind = kind
        let groups = kind == .live
            ? catalog.liveSections.map { Row(id: $0.group.rawValue, name: $0.group.rawValue) }
            : catalog.genres.map { Row(id: $0.genre.rawValue, name: $0.genre.rawValue) }
        let categories = catalog.sections.map { Row(id: $0.category.id, name: $0.category.name) }
        _groups = State(initialValue: groups.arranged(by: model.order(of: .groups, in: kind), id: \.id))
        _categories = State(initialValue: categories.arranged(by: model.order(of: .categories, in: kind), id: \.id))
    }

    var body: some View {
        NavigationStack {
            List {
                section(kind == .live ? "Ana kategoriler" : "Türler", rows: $groups, level: .groups)
                section("Hesabının kategorileri", rows: $categories, level: .categories)
                Section {
                    Button("İlk sıraya dön", role: .destructive) {
                        model.setOrder([], of: .groups, in: kind)
                        model.setOrder([], of: .categories, in: kind)
                        dismiss()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Sırala")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { dismiss() } }
        }
    }

    @ViewBuilder
    private func section(_ title: String, rows: Binding<[Row]>, level: ListLevel) -> some View {
        if !rows.wrappedValue.isEmpty {
            Section {
                ForEach(rows.wrappedValue) { row in
                    HStack {
                        Text(row.name)
                        Spacer()
                        Button("En üste taşı", systemImage: "arrow.up.to.line") {
                            move(row, in: rows, level: level, toTop: true)
                        }
                        Button("En alta taşı", systemImage: "arrow.down.to.line") {
                            move(row, in: rows, level: level, toTop: false)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
                .onMove { from, to in
                    rows.wrappedValue.move(fromOffsets: from, toOffset: to)
                    save(rows.wrappedValue, level: level)
                }
            } header: {
                Text(title)
            } footer: {
                if level == .groups {
                    Text("Sağdaki çizgilerden tutup sürükle. Oklar satırı en üste veya en alta taşır.")
                }
            }
        }
    }

    private func move(_ row: Row, in rows: Binding<[Row]>, level: ListLevel, toTop: Bool) {
        withAnimation {
            rows.wrappedValue.removeAll { $0.id == row.id }
            rows.wrappedValue.insert(row, at: toTop ? 0 : rows.wrappedValue.count)
        }
        save(rows.wrappedValue, level: level)
    }

    private func save(_ rows: [Row], level: ListLevel) {
        model.setOrder(rows.map(\.id), of: level, in: kind)
    }
}
