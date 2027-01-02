import StreamCore
import SwiftUI

/// Radyo sayfasının üstündeki kartlarda hangi radyoların, hangi sırayla çalacağı. Her bölümün kendi seçimi vardır.
enum RadioCardChoice {
    /// Kapalıyken listedeki sıra izlenir. Öteki sekmelerin karışık düğmesinden ayrıdır.
    static let orderKey = "radyoKartKarisik"
    static let listKeys = [key(of: .countries), key(of: .genres), key(of: .account)].compactMap { $0 }

    /// Sıra henüz seçilmediyse eskiden bütün sekmelerde ortak olan düğmenin hâli geçerlidir.
    static var isShuffledAtFirst: Bool { UserDefaults.standard.bool(forKey: CardOrder.key) }
    static var isShuffled: Bool { UserDefaults.standard.object(forKey: orderKey) as? Bool ?? isShuffledAtFirst }

    /// Favorilerde seçilecek liste yoktur.
    static func key(of kind: SongMix.Kind) -> String? {
        switch kind {
        case .countries: "radyoKartListesi-ulke"
        case .genres: "radyoKartListesi-tur"
        case .account: "radyoKartListesi-iptv"
        case .favorites: nil
        }
    }

    /// Seçim yapılmadıysa boştur, kartlarda bölümün bütün radyoları gezilir.
    static func list(of kind: SongMix.Kind) -> String {
        key(of: kind).flatMap { UserDefaults.standard.string(forKey: $0) } ?? ""
    }

    static func save(_ list: String, of kind: SongMix.Kind) {
        guard let key = key(of: kind) else { return }
        UserDefaults.standard.set(list, forKey: key)
    }

    static func title(of list: String, in kind: SongMix.Kind) -> String {
        guard !list.isEmpty else { return everything(in: kind) }
        if let code = RadioTour.country(of: list) { return RadioCountry.name(of: code) }
        if let mix = RadioTour.mix(of: list) { return mix.title }
        // IPTV'de listenin kendisi kategorinin adıdır.
        return RadioGenre(rawValue: list)?.title ?? list
    }

    static func everything(in kind: SongMix.Kind) -> String {
        switch kind {
        case .countries: tr("Bütün ülkeler")
        case .genres: tr("Bütün türler")
        case .account: tr("Bütün IPTV radyoların")
        case .favorites: tr("Favoriler")
        }
    }

    /// Radio Browser'daki bir ülkenin veya türün radyoları, en çok dinlenen başta.
    static func stations(of list: String) async -> [RadioStation] {
        let directory = RadioDirectory(http: URLSessionFetcher())
        if let country = RadioTour.country(of: list) { return (try? await directory.stations(in: country)) ?? [] }
        if let mix = RadioTour.mix(of: list) { return (try? await directory.stations(of: mix)) ?? [] }
        guard let genre = RadioGenre(rawValue: list) else { return [] }
        return (try? await directory.stations(of: genre)) ?? []
    }
}

/// Kartların altındaki satır: seçili liste ve sıra görünür, dokununca seçim sayfası açılır.
struct RadioCardChoiceRow: View {
    @AppStorage(RadioCardChoice.orderKey) private var isShuffled = RadioCardChoice.isShuffledAtFirst
    @State private var isOpen = false
    let mix: SongMix
    /// Hesaplardaki radyo kategorileri.
    var categories: [String] = []

    var body: some View {
        Button { isOpen = true } label: {
            HStack {
                Text(tr("Ne çalsın"))
                Spacer()
                Text(summary).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $isOpen) { RadioCardChoicePage(mix: mix, categories: categories) }
    }

    private var summary: String {
        let order = isShuffled ? tr("Karışık") : tr("Sırayla")
        return "\(RadioCardChoice.title(of: mix.list, in: mix.kind)) · \(order)"
    }
}

private struct RadioCardChoicePage: View {
    private struct Choice: Identifiable {
        let id: String
        let title: String
        var count: Int?
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage(RadioCardChoice.orderKey) private var isShuffled = RadioCardChoice.isShuffledAtFirst
    @State private var countries: [RadioCountry] = []
    @State private var hasFailed = false
    @State private var query = ""
    let mix: SongMix
    let categories: [String]

    private var choices: [Choice] {
        switch mix.kind {
        case .countries:
            // Türkiye en üstte, kalanı radyo sayısına göre.
            return (countries.filter { $0.code == "TR" } + countries.filter { $0.code != "TR" }).map { country in
                Choice(id: RadioTour.list(ofCountry: country.code), title: country.name, count: country.stationCount)
            }
        case .genres:
            let turkish = TurkishMix.allCases.map { Choice(id: RadioTour.list(of: $0), title: $0.title) }
            return turkish + RadioGenre.allCases.map { Choice(id: $0.rawValue, title: $0.title) }
        case .account: return categories.map { Choice(id: $0, title: $0) }
        case .favorites: return []
        }
    }

    private var found: [Choice] {
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? choices : choices.filter { $0.title.localizedStandardContains(words) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section(tr("Çalma sırası")) {
                    Picker(tr("Çalma sırası"), selection: $isShuffled) {
                        Text(tr("Sırayla")).tag(false)
                        Text(tr("Karışık")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section(tr("Hangi radyolar")) {
                    if query.isEmpty { row(Choice(id: "", title: RadioCardChoice.everything(in: mix.kind))) }
                    ForEach(found) { row($0) }
                    if mix.kind == .countries, countries.isEmpty {
                        if hasFailed {
                            Text(tr("Radyo listesi alınamadı")).foregroundStyle(.secondary)
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(tr("Ara")))
            .navigationTitle(tr("Ne çalsın"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Bitti")) { dismiss() } }
            }
            .task { await loadCountries() }
        }
    }

    private func row(_ choice: Choice) -> some View {
        Button {
            mix.choose(choice.id)
            dismiss()
        } label: {
            HStack {
                Text(choice.title)
                Spacer()
                if let count = choice.count { Text(count, format: .number).foregroundStyle(.secondary) }
                if mix.list == choice.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(mix.list == choice.id ? .isSelected : [])
    }

    private func loadCountries() async {
        guard mix.kind == .countries, countries.isEmpty else { return }
        hasFailed = false
        let all = (try? await RadioDirectory(http: URLSessionFetcher()).countries()) ?? []
        guard !Task.isCancelled else { return }
        countries = all
        hasFailed = all.isEmpty
    }
}
