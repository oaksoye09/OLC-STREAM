import StreamCore
import SwiftUI

/// Ana sayfadaki satırları sıralama, gizleme ve kategori ekleme.
struct HomeSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(HomeRow.storageKey) private var savedRows = ""
    @AppStorage(HomeRow.hiddenKey) private var savedHidden = ""
    @AppStorage(HomeRow.openedKey) private var savedOpened = ""
    @AppStorage(HomeRow.simpleKey) private var isSimple = false
    @AppStorage(HomeRow.simpleFavoritesKey) private var simpleFavorites = true
    @AppStorage(HomeRow.capsulesKey) private var showsCapsules = false
    @AppStorage(HomeRow.accountLimitKey) private var accountLimit = 0
    @AppStorage(HomeRow.detailLimitKey) private var detailLimit = 0

    var body: some View {
        let choices = HomeChoice.all(from: HomeRow.rows(from: savedRows))
        List {
            Section {
                Toggle(tr("Sade ana sayfa modu"), isOn: $isSimple)
                if isSimple { Toggle(tr("Sade ana sayfada favorileri göster"), isOn: $simpleFavorites) }
                Toggle(tr("Hesap kapsülleri"), isOn: $showsCapsules)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Yalnızca bölüm kutuları, son izlediklerin ve açıksa favorilerin görünür. Alt çubuk kalkar, bölümlere kutulardan girilir, sol alttaki ev düğmesi geri getirir."))
                    Text(tr("Hesap kapsülleri ana sayfanın üstünde durur. Dokununca o hesabın içeriği listelerde görünür ya da gizlenir."))
                }
            }
            Section {
                ForEach(choices) { choice in
                    Toggle(isOn: shown(choice.rows)) { label(of: choice) }
                        .deleteDisabled(!isCategory(choice.rows[0]))
                }
                .onMove { from, to in
                    var moved = choices
                    moved.move(fromOffsets: from, toOffset: to)
                    save(moved)
                }
                .onDelete { offsets in
                    var left = choices
                    left.remove(atOffsets: offsets)
                    save(left)
                }
            } header: {
                Text(tr("Kutular ve sıra"))
            } footer: {
                Text(tr("Sağdaki çizgilerden tutup sırala, anahtarla göster ya da gizle. İçeriği olmayan satır ana sayfada görünmez."))
            }
            .disabled(isSimple)
            Section(tr("Favoriler")) {
                ForEach(HomeGroup.favorites.members, id: \.self) { row in
                    Toggle(isOn: shown([.standard(row)])) { Label(row.title, systemImage: favoriteSymbol(row)) }
                }
            }
            .disabled(isSimple)
            Section(tr("Gösterilecek hesap sayısı")) {
                limitPicker(.accounts, $accountLimit)
                limitPicker(.accountDetails, $detailLimit)
            }
            .disabled(isSimple)
            Section(tr("Ana sayfaya kategori ekle")) {
                ForEach(MediaKind.allCases, id: \.self) { kind in
                    NavigationLink { HomeCategoryPicker(kind: kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                }
            }
            Section {
                Button(tr("Sırayı sıfırla")) { resetOrder() }.disabled(savedRows.isEmpty)
                Button(tr("İlk haline dön")) {
                    savedRows = ""
                    savedHidden = ""
                    savedOpened = ""
                    isSimple = false
                    showsCapsules = false
                }
                .disabled(savedRows.isEmpty && savedHidden.isEmpty && savedOpened.isEmpty && !isSimple && !showsCapsules)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(tr("Ana sayfa"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var hidden: Set<String> { HomeRow.hidden(from: savedHidden) }

    /// Gruptan biri açıksa grup açık görünür, anahtar hepsini birlikte değiştirir.
    private func shown(_ rows: [HomeRow]) -> Binding<Bool> {
        Binding(
            get: {
                let opened = HomeRow.hidden(from: savedOpened)
                return rows.contains { $0.isShown(hidden: hidden, opened: opened) }
            },
            set: { isShown in rows.forEach { show($0, isShown) } }
        )
    }

    private func save(_ choices: [HomeChoice]) {
        savedRows = HomeRow.save(choices.flatMap(\.rows).map(\.id))
    }

    /// Eklenen kategoriler silinmez, sona geçer.
    private func resetOrder() {
        let categories = HomeRow.rows(from: savedRows).filter(isCategory)
        let standard = HomeRow.Standard.allCases.map { HomeRow.standard($0) }
        savedRows = categories.isEmpty ? "" : HomeRow.save((standard + categories).map(\.id))
    }

    private func favoriteSymbol(_ row: HomeRow.Standard) -> String {
        switch row {
        case .favoriteChannels: "tv"
        case .favoriteMovies: "film"
        default: "play.rectangle.on.rectangle"
        }
    }

    private func limitPicker(_ row: HomeRow.Standard, _ limit: Binding<Int>) -> some View {
        Picker(row.title, selection: limit) {
            ForEach(1...6, id: \.self) { Text(tr("\($0) hesap")).tag($0) }
            Text(tr("Hepsi")).tag(0)
        }
    }

    private func label(of choice: HomeChoice) -> some View {
        let note = note(of: choice)
        return HStack(spacing: 12) {
            Image(systemName: choice.group?.symbol ?? symbol(of: choice.rows[0])).foregroundStyle(.tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(choice.group?.title ?? title(of: choice.rows[0]))
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func note(of choice: HomeChoice) -> String? {
        if let group = choice.group { return group.note }
        if case .standard(let row) = choice.rows[0] { return row.note }
        return nil
    }

    private func symbol(of row: HomeRow) -> String {
        switch row {
        case .standard(let row): row.symbol
        case .category(let kind, _): kind.symbol
        }
    }

    private func show(_ row: HomeRow, _ isShown: Bool) {
        if case .standard(let standard) = row, standard.isOptional {
            var ids = HomeRow.hidden(from: savedOpened)
            if isShown { ids.insert(row.id) } else { ids.remove(row.id) }
            savedOpened = HomeRow.save(ids.sorted())
            return
        }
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
            model.catalog(of: kind)?.sections.first { $0.id == id }?.category.name ?? tr("Bulunamayan kategori")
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
                    if isAdded { Image(systemName: "checkmark").accessibilityLabel(tr("Ana sayfada")) }
                }
            }
        }
        .searchable(text: $search, prompt: tr("Kategori ara"))
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(kind) }
    }
}
