import StreamCore
import SwiftUI

/// Uygulama simgesi ve menü rengi.
struct AppearanceView: View {
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(IconTheme.storageKey) private var theme = ""
    @AppStorage(IconChange.storageKey) private var change = IconChange.random
    @AppStorage(AppColor.dailyKey) private var changes = false
    @AppStorage(IconChange.hoursKey) private var hours = IconChange.defaultHours
    @AppStorage(AppColor.menuKey) private var menu = ""
    @AppStorage(Palette.storageKey) private var palette = ""
    @AppStorage(HomeDesign.storageKey) private var homeDesign = HomeDesign.standard
    @AppStorage(ScreenDesign.storageKey) private var screenDesign = ScreenDesign.standard
    @AppStorage(Interface.storageKey) private var interface = Interface.modern
    @AppStorage(ColorMode.storageKey) private var mode = ColorMode.system
    @AppStorage(TextStyle.storageKey) private var textStyle = TextStyle.standard
    @AppStorage(TextScale.storageKey) private var textScale = TextScale.medium
    @AppStorage(PosterSize.storageKey) private var posterSize = PosterSize.medium
    @AppStorage(EpisodeLayout.storageKey) private var episodes = EpisodeLayout.vertical

    var body: some View {
        List {
            Section {
                NavigationLink { ThemePicker() } label: { LabeledContent(tr("Tema"), value: themeName) }
                NavigationLink { BackgroundPicker() } label: { LabeledContent(tr("Arka plan rengi"), value: backgroundName) }
            }
            Section(tr("Ekran")) {
                Picker(tr("Arayüz"), selection: $interface) { ForEach(Interface.allCases) { Text($0.name).tag($0) } }
                NavigationLink { HomeDesignPicker() } label: { LabeledContent(tr("Ana sayfa tasarımı"), value: homeDesign.name) }
                NavigationLink { ScreenDesignPicker() } label: { LabeledContent(tr("Ekran tasarımı"), value: screenDesign.name) }
                    .disabled(interface == .classic)
                NavigationLink(tr("Sekme çubuğu")) { TabBarSettings() }
                Picker(tr("Gece modu"), selection: $mode) { ForEach(ColorMode.allCases) { Text($0.name).tag($0) } }
                Picker(tr("Yazı stili"), selection: $textStyle) { ForEach(TextStyle.allCases) { Text($0.name).tag($0) } }
                Picker(tr("Yazı boyutu"), selection: $textScale) { ForEach(TextScale.allCases) { Text($0.name).tag($0) } }
                Picker(tr("Afiş boyutu"), selection: $posterSize) { ForEach(PosterSize.allCases) { Text($0.name).tag($0) } }
                Picker(tr("Dizi bölümleri"), selection: $episodes) { ForEach(EpisodeLayout.allCases) { Text($0.name).tag($0) } }
            }
            Section {
                NavigationLink { AppIconView() } label: { LabeledContent(tr("Uygulama simgesi"), value: changes ? change.name : iconName) }
            }
            Section {
                Picker(tr("Menü rengi"), selection: $menu) {
                    Text(Palette.find(palette).accent == nil ? tr("Simge rengiyle aynı") : tr("Temayla aynı")).tag("")
                    ForEach(AppColor.allCases) { Text($0.name).tag($0.rawValue) }
                    ForEach(PlainColor.allCases) { Text($0.name).tag($0.rawValue) }
                }
            } footer: {
                Text(tr("Alttaki seçili sekmenin ve düğmelerin rengi."))
            }
        }
        .modifier(MenuTint())
        // Yeni görünüm hemen ana sayfada görülür.
        .onChange(of: interface) { AppLinks.shared.requestsHome = true }
        .navigationTitle(tr("Görünüm"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var themeName: String { Palette.themes.first { $0.id == palette }?.name ?? tr("Kendi rengin") }
    private var backgroundName: String { Palette.backgrounds.first { $0.id == palette }?.name ?? tr("Temanınki") }
    private var iconName: String { IconTheme(rawValue: theme)?.name ?? icon.name }
}

/// Simge seçimi: çizimli temalar, renkler ve kendiliğinden değişim.
struct AppIconView: View {
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(IconTheme.storageKey) private var theme = ""
    @AppStorage(AppColor.alwaysDarkKey) private var alwaysDark = false
    @AppStorage(IconChange.storageKey) private var change = IconChange.random
    @AppStorage(AppColor.dailyKey) private var changes = false
    @AppStorage(IconChange.hoursKey) private var hours = IconChange.defaultHours
    @AppStorage(IconGroup.skippedKey) private var skipped = ""

    var body: some View {
        List {
            Section {
                Toggle(tr("Simge kendiliğinden değişsin"), isOn: $changes)
                if changes {
                    Picker(tr("Simge değişimi"), selection: $change) { ForEach(IconChange.allCases) { Text($0.name).tag($0) } }
                    Picker(tr("Süre"), selection: $hours) {
                        ForEach(IconPace.hourChoices, id: \.self) { Text(IconChange.title(hours: $0)).tag($0) }
                    }
                    ForEach(IconGroup.allCases) { Toggle($0.name, isOn: joinsShuffle($0)) }
                }
            } footer: {
                Text(changeNote)
            }
            themes(tr("Sanat"), tr("Dünyaca ünlü tablolar."), IconTheme.art)
            themes(tr("Klasik"), tr("Ay, güneş ve yıldızlar."), IconTheme.classic)
            themes(tr("Ay ve yıldız"), tr("Hilalin içinde play."), IconTheme.moons)
            themes(tr("Manzaralar"), tr("Kapadokya'dan Boğaz'a."), IconTheme.views)
            themes(tr("Gökyüzü renkleri"), tr("Şafaktan geceye yumuşak geçişler."), IconTheme.sky)
            themes(tr("Ekran ve müzik"), tr("Sinema, televizyon ve plak."), IconTheme.screen)
            Section {
                grid {
                    ForEach(AppColor.allCases) { color in
                        Button { choose(color) } label: {
                            IconChoice(picture: color.picture, name: color.name, isChosen: theme.isEmpty && color == icon, alwaysDark: alwaysDark)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Toggle(tr("Her zaman koyu"), isOn: $alwaysDark)
            } header: {
                Text(tr("Renkler"))
            } footer: {
                Text(tr("Telefon koyu moda geçince renkli simgeler de koyu haline geçer."))
            }
        }
        .onChange(of: alwaysDark) { Task { await AppColor.applyIcon() } }
        .navigationTitle(tr("Uygulama simgesi"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var changeNote: String {
        if !changes { return tr("Simge sen değiştirene kadar aynı kalır.") }
        return tr("Yalnızca açık olan kategorilerden seçilir. Süre dolunca simge, uygulamadan ilk çıkışında değişir. iPhone o anda izin vermezse bir sonraki açışında değişir.")
    }

    private func joinsShuffle(_ group: IconGroup) -> Binding<Bool> {
        Binding {
            !IconGroup.parse(skipped).contains(group)
        } set: { joins in
            var groups = IconGroup.parse(skipped)
            if joins { groups.remove(group) } else { groups.insert(group) }
            skipped = groups.map(\.rawValue).sorted().joined(separator: ",")
        }
    }

    private func themes(_ title: String, _ subtitle: String, _ items: [IconTheme]) -> some View {
        Section {
            grid {
                ForEach(items) { item in
                    Button { choose(item) } label: {
                        IconChoice(picture: item.picture, name: item.name, isChosen: theme == item.rawValue, alwaysDark: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold()).foregroundStyle(.primary)
                Text(subtitle).font(.footnote)
            }
            .textCase(nil)
        }
    }

    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12, alignment: .top)], spacing: 16, content: content)
            .padding(.vertical, 8)
    }

    private func choose(_ color: AppColor) {
        icon = color
        theme = ""
        Task { await AppColor.applyIcon() }
    }

    private func choose(_ item: IconTheme) {
        theme = item.rawValue
        Task { await AppColor.applyIcon() }
    }
}

private struct IconChoice: View {
    let picture: String
    let name: String
    let isChosen: Bool
    let alwaysDark: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 6) {
            Image(picture)
                .resizable()
                .scaledToFit()
                .environment(\.colorScheme, alwaysDark ? .dark : scheme)
                .clipShape(.rect(cornerRadius: 15))
                .padding(4)
                .overlay(alignment: .topTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, .yellow)
                    }
                }
                .frame(width: 72, height: 72)
            Text(name).font(.caption).multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
