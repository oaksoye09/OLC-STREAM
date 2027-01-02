import StreamCore
import SwiftUI

/// Yeni adı sorulan kanal veya kategori.
enum NameTarget {
    case channel(MediaItem)
    case category(MediaCategory)
}

/// Basılı tutma menüsündeki "Yeniden adlandır". Pencereyi kök ekran açar, menü kapanınca satırın kendisi kaybolabilir.
struct RenameButton: View {
    let channel: MediaItem

    var body: some View {
        Button(tr("Yeniden adlandır"), systemImage: "pencil") { NameRequests.shared.target = .channel(channel) }
    }
}

@MainActor
@Observable
final class NameRequests {
    static let shared = NameRequests()
    var target: NameTarget?
}

struct NameEditing: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var target: NameTarget?
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: target != nil) { if target != nil { text = current } }
            .alert(tr("Yeniden adlandır"), isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
                TextField(tr("Ad"), text: $text)
                Button(tr("Kaydet")) { save(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                Button(tr("Asıl adına dön"), role: .destructive) { save("") }
                Button(tr("Vazgeç"), role: .cancel) { target = nil }
            } message: {
                Text(tr("Yalnızca görünen ad değişir."))
            }
    }

    private var current: String {
        switch target {
        case .channel(let item): item.shownName
        case .category(let category): category.shownName
        case nil: ""
        }
    }

    private func save(_ name: String) {
        switch target {
        case .channel(let item): Names.shared.rename([item] + model.variants(of: item), to: name)
        case .category(let category): Names.shared.rename(category, to: name)
        case nil: break
        }
        target = nil
    }
}

/// Ayarlar > Listeler.
struct ListSettingsView: View {
    @State private var names = Names.shared

    var body: some View {
        List {
            Section(tr("Düzenleme")) {
                NavigationLink { FavoriteOrderView() } label: { Label(tr("Favorileri sırala"), systemImage: "star") }
                NavigationLink { LeaguePicker() } label: { Label(tr("Sporlar ve ligler"), systemImage: "sportscourt") }
            }
            Section(tr("Adlar")) {
                Toggle(isOn: Binding(get: { names.isPlain }, set: { names.setPlain($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Başlıkları sadeleştir"))
                        Text(tr("Kanal ve film adlarında TR:, |US|, 4K, FHD gibi etiketler yazmaz")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                NavigationLink { HiddenWordsView() } label: { LabeledContent(tr("Silinecek kelimeler"), value: "\(names.words.count)") }
            }
        }
        .navigationTitle(tr("Listeler"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Favori kanal, film ve dizilerin sırası.
private struct FavoriteOrderView: View {
    @Environment(AppModel.self) private var model
    @State private var kind = MediaKind.live

    var body: some View {
        let items = model.favorites.filter { $0.kind == kind }
        List {
            Picker(tr("Bölüm"), selection: $kind) {
                ForEach(MediaKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            ForEach(items) { item in
                HStack(spacing: 12) {
                    Artwork(item: item).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 8))
                    Text(item.shownName).lineLimit(2)
                }
            }
            .onMove { from, to in
                var moved = items
                moved.move(fromOffsets: from, toOffset: to)
                model.arrangeFavorites(moved)
            }
            .onDelete { offsets in
                for index in offsets { model.toggleFavorite(items[index]) }
            }
        }
        .environment(\.editMode, .constant(.active))
        .overlay {
            if items.isEmpty { ContentUnavailableView(tr("Henüz favori yok"), systemImage: "star") }
        }
        .navigationTitle(tr("Favorileri sırala"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Ayarlar > Listeler > Silinecek kelimeler.
struct HiddenWordsView: View {
    @State private var names = Names.shared
    @State private var word = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField(tr("Kelime, örneğin Dublaj"), text: $word)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button(tr("Ekle"), systemImage: "plus.circle.fill", action: add)
                        .labelStyle(.iconOnly)
                        .disabled(trimmed.isEmpty)
                }
            } footer: {
                Text(tr("Bu kelimeler film ve dizi adlarında görünmez. Kanal adları değişmez."))
            }
            if !names.words.isEmpty {
                Section {
                    ForEach(names.words, id: \.self) { Text($0) }
                        .onDelete { offsets in
                            var words = names.words
                            words.remove(atOffsets: offsets)
                            names.setWords(words)
                        }
                }
            }
        }
        .toolbar { if !names.words.isEmpty { EditButton() } }
        .navigationTitle(tr("Silinecek kelimeler"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var trimmed: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        guard !trimmed.isEmpty else { return }
        if !names.words.contains(trimmed) { names.setWords(names.words + [trimmed]) }
        word = ""
    }
}

/// Afişi veya bilgisi yanlış gelen film ve dizinin doğrusu buradan seçilir.
struct MatchFixer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    let onChange: @MainActor () -> Void
    @State private var query = ""
    @State private var results: [TitleInfo] = []
    @State private var isSearching = false
    @State private var hasFailed = false

    var body: some View {
        NavigationStack {
            List {
                if Names.shared.match(of: item) != nil {
                    Button(tr("Seçimimi kaldır"), systemImage: "arrow.uturn.backward", role: .destructive) { choose(nil) }
                }
                ForEach(results) { title in
                    Button { choose(title) } label: { row(title) }.buttonStyle(.plain)
                }
            }
            .overlay {
                if isSearching, results.isEmpty {
                    ProgressView()
                } else if results.isEmpty, hasFailed {
                    ContentUnavailableView(tr("Aranamadı"), systemImage: "wifi.exclamationmark", description: Text(tr("İnternetini kontrol edip yeniden dene.")))
                } else if results.isEmpty, !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Film veya dizi adı"))
            .navigationTitle(tr("Eşleşmeyi düzelt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Vazgeç")) { dismiss() } } }
        }
        .onAppear { if query.isEmpty { query = item.shownName } }
        .task(id: query) { await search() }
    }

    private func row(_ title: TitleInfo) -> some View {
        HStack(spacing: 14) {
            AsyncImage(url: title.posterURL) { $0.resizable().scaledToFill() } placeholder: { Color(.tertiarySystemFill) }
                .frame(width: 54, height: 81)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(title.name).font(.headline)
                if let year = title.year { Text(String(year)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if Names.shared.match(of: item)?.id == title.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .contentShape(.rect)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1 else { return results = [] }
        try? await Task.sleep(for: .seconds(0.4))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await model.titles.guide.search(text, kind: item.kind)
            guard !Task.isCancelled else { return }
            results = found
            hasFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            hasFailed = true
        }
    }

    private func choose(_ title: TitleInfo?) {
        model.setMatch(title, for: item)
        onChange()
        dismiss()
    }
}

/// Film ve dizi sayfasındaki düğme.
struct MatchButton: View {
    let item: MediaItem
    let onChange: @MainActor () -> Void
    @State private var isOpen = false

    var body: some View {
        Button(tr("Eşleşmeyi düzelt"), systemImage: "wand.and.rays") { isOpen = true }
            .font(.footnote)
            .sheet(isPresented: $isOpen) { MatchFixer(item: item, onChange: onChange).modifier(MenuTint()) }
    }
}
