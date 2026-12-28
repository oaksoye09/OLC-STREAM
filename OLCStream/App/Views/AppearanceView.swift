import SwiftUI

/// Uygulama simgesi ve menü rengi.
struct AppearanceView: View {
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(AppColor.alwaysDarkKey) private var alwaysDark = false
    @AppStorage(AppColor.dailyKey) private var daily = false
    @AppStorage(AppColor.menuKey) private var menu = ""
    @AppStorage(ColorMode.storageKey) private var mode = ColorMode.system
    @AppStorage(TextStyle.storageKey) private var textStyle = TextStyle.standard
    @AppStorage(TextScale.storageKey) private var textScale = TextScale.medium
    @AppStorage(PosterSize.storageKey) private var posterSize = PosterSize.medium
    @AppStorage(EpisodeLayout.storageKey) private var episodes = EpisodeLayout.vertical

    var body: some View {
        List {
            Section("Ekran") {
                NavigationLink("Sekme çubuğu") { TabBarSettings() }
                Picker("Gece modu", selection: $mode) { ForEach(ColorMode.allCases) { Text($0.name).tag($0) } }
                Picker("Yazı stili", selection: $textStyle) { ForEach(TextStyle.allCases) { Text($0.name).tag($0) } }
                Picker("Yazı boyutu", selection: $textScale) { ForEach(TextScale.allCases) { Text($0.name).tag($0) } }
                Picker("Afiş boyutu", selection: $posterSize) { ForEach(PosterSize.allCases) { Text($0.name).tag($0) } }
                Picker("Dizi bölümleri", selection: $episodes) { ForEach(EpisodeLayout.allCases) { Text($0.name).tag($0) } }
            }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 16) {
                    ForEach(AppColor.allCases) { color in
                        Button { choose(color) } label: { IconChoice(color: color, isChosen: color == icon, alwaysDark: alwaysDark) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
                Toggle("Her zaman koyu", isOn: $alwaysDark)
                Toggle("Her gün başka renk", isOn: $daily)
            } header: {
                Text("Uygulama simgesi")
            } footer: {
                Text("Telefon koyu moda geçince simge de koyu haline geçer. \"Her gün başka renk\" açıkken simge o gün uygulamayı ilk açtığında değişir ve iPhone bunu bildirir.")
            }
            Section {
                Picker("Menü rengi", selection: $menu) {
                    Text("Simgeyle aynı").tag("")
                    ForEach(AppColor.allCases) { Text($0.name).tag($0.rawValue) }
                    ForEach(PlainColor.allCases) { Text($0.name).tag($0.rawValue) }
                }
            } footer: {
                Text("Alttaki seçili sekmenin ve düğmelerin rengi.")
            }
        }
        .onChange(of: alwaysDark) { Task { await AppColor.applyIcon() } }
        .navigationTitle("Görünüm")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ color: AppColor) {
        icon = color
        Task { await AppColor.applyIcon() }
    }
}

private struct IconChoice: View {
    let color: AppColor
    let isChosen: Bool
    let alwaysDark: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 6) {
            Image(color.picture)
                .resizable()
                .scaledToFit()
                .environment(\.colorScheme, alwaysDark ? .dark : scheme)
                .clipShape(.rect(cornerRadius: 15))
                .padding(4)
                .overlay {
                    if isChosen { RoundedRectangle(cornerRadius: 19).strokeBorder(.primary, lineWidth: 2.5) }
                }
                .frame(width: 72, height: 72)
            Text(color.name).font(.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(color.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
