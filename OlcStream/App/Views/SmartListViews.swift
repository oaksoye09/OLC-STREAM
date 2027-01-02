import StreamCore
import SwiftUI

/// Film ve Dizi sayfalarında akıllı listelerin satırları.
struct SmartListRows: View {
    @State private var names = Names.shared
    @State private var edited: SmartList?
    let kind: MediaKind

    var body: some View {
        let lists = names.lists.filter { $0.kind == kind }
        RowGroup(title: tr("Akıllı listeler")) {
            Button(tr("Ekle"), systemImage: "plus") { edited = SmartList(name: "", kind: kind) }
        } content: {
            if lists.isEmpty {
                Text(tr("Kuralı sen koy, liste kendini güncellesin."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            ForEach(lists) { list in
                NavigationLink(value: list) { RowLabel(title: list.name, symbol: "wand.and.stars") }
            }
        }
        .sheet(item: $edited) { SmartListEditor(list: $0, isNew: true).modifier(MenuTint()) }
    }
}

struct SmartListPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var names = Names.shared
    @State private var items: [MediaItem]?
    @State private var isEditing = false

    private var list: SmartList? { names.lists.first { $0.id == id } }

    var body: some View {
        Group {
            if let items, let list {
                if items.isEmpty {
                    ContentUnavailableView(
                        tr("Kurala uyan yok"), systemImage: "wand.and.stars",
                        description: Text(tr("Kuralı gevşetmeyi dene. Puanı veya eklenme gününü her hesap bildirmez.")))
                } else {
                    CategoryView(title: list.name, items: items)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(list?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button(tr("Düzenle"), systemImage: "slider.horizontal.3") { isEditing = true } }
        }
        .sheet(isPresented: $isEditing) {
            if let list { SmartListEditor(list: list, isNew: false).modifier(MenuTint()) }
        }
        .onChange(of: list == nil) { if list == nil { dismiss() } }
        .task(id: Request(list: list, refresh: model.lastRefresh)) {
            guard let list, let catalog = model.catalog(of: list.kind) else { return }
            let found = await Self.items(list, catalog)
            if !Task.isCancelled { items = found }
        }
    }

    private struct Request: Equatable {
        let list: SmartList?
        let refresh: Date?
    }

    /// On binlerce yapım ekranı bekletmeden taranır.
    @concurrent
    nonisolated static func items(_ list: SmartList, _ catalog: Catalog) async -> [MediaItem] { list.items(in: catalog) }
}

struct SmartListEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var list: SmartList
    let isNew: Bool

    private static let years = Array((1950...Calendar.current.component(.year, from: .now)).reversed())

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField(tr("Liste adı"), text: $list.name) }
                Section {
                    Picker(tr("En az puan"), selection: $list.minimumRating) {
                        Text(tr("Fark etmez")).tag(0.0)
                        ForEach([5.0, 6.0, 7.0, 7.5, 8.0, 8.5, 9.0], id: \.self) { rating in
                            Text(rating.formatted(.number.precision(.fractionLength(0...1)))).tag(rating)
                        }
                    }
                    Picker(tr("İlk yıl"), selection: $list.firstYear) { years }
                    Picker(tr("Son yıl"), selection: $list.lastYear) { years }
                    Picker(tr("Eklenme"), selection: $list.addedWithinDays) {
                        Text(tr("Fark etmez")).tag(0)
                        ForEach([1, 3, 7, 30, 90], id: \.self) { Text(tr("Son \($0) gün")).tag($0) }
                    }
                    Toggle(tr("Yalnızca 4K"), isOn: $list.onlyUltraHD)
                    TextField(tr("Adında geçen kelime"), text: $list.word).autocorrectionDisabled()
                } header: {
                    Text(tr("Kurallar"))
                } footer: {
                    Text(tr("Puan, hesabının bildirdiği puandır. Bir bilgi istersen onu bildirmeyen yapımlar listeye girmez."))
                }
                Section(tr("Türler")) {
                    ForEach(Genre.allCases, id: \.self) { genre in
                        Toggle(genre.shownValue, isOn: Binding(
                            get: { list.genres.contains(genre) },
                            set: { isOn in
                                list.genres.removeAll { $0 == genre }
                                if isOn { list.genres.append(genre) }
                            }))
                    }
                }
                Section {
                    Picker(tr("Sıralama"), selection: $list.order) {
                        ForEach(SmartList.Order.allCases, id: \.self) { Text($0.shownValue).tag($0) }
                    }
                }
                if !isNew {
                    Section {
                        Button(tr("Listeyi sil"), role: .destructive) {
                            Names.shared.setLists(Names.shared.lists.filter { $0.id != list.id })
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? tr("Yeni akıllı liste") : tr("Akıllı liste"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Vazgeç")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Kaydet"), action: save).disabled(name.isEmpty) }
            }
        }
    }

    private var name: String { list.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder
    private var years: some View {
        Text(tr("Fark etmez")).tag(Int?.none)
        ForEach(Self.years, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
    }

    private func save() {
        list.name = name
        Names.shared.save(list)
        dismiss()
    }
}
