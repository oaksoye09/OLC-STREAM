import StreamCore
import SwiftUI

/// Ayarlar > Görünüm > Tema.
struct ThemePicker: View {
    @AppStorage(Palette.storageKey) private var chosen = ""
    @AppStorage(AppColor.menuKey) private var menu = ""

    var body: some View {
        List {
            Section {
                ForEach(Palette.themes) { theme in
                    Button { choose(theme) } label: { row(theme) }
                        .accessibilityAddTraits(theme.id == chosen ? .isSelected : [])
                }
            } footer: {
                Text(tr("Carbon telefonun gece moduna uyar. Ötekiler Açık dışında hep koyudur."))
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
        .modifier(MenuTint())
        .navigationTitle(tr("Tema"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ theme: Palette) {
        chosen = theme.id
        if theme.accent != nil { menu = "" }
    }

    private func row(_ theme: Palette) -> some View {
        HStack(spacing: 14) {
            Image(systemName: theme.symbol).foregroundStyle(.tint).frame(width: 28)
            Text(theme.name).foregroundStyle(Color.primary)
            Spacer()
            if theme.id == chosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .contentShape(.rect)
    }
}

/// Ayarlar > Görünüm > Arka plan rengi.
struct BackgroundPicker: View {
    @AppStorage(Palette.storageKey) private var chosen = ""
    @AppStorage(AppColor.menuKey) private var menu = ""

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(tr("Renge bas, hemen uygulanır. Vurgu rengi de ona göre değişir."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(Palette.backgrounds) { palette in
                        Button {
                            chosen = palette.id
                            menu = ""
                        } label: { card(palette) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(palette.id == chosen ? .isSelected : [])
                    }
                }
                Button(tr("Varsayılana dön"), systemImage: "arrow.uturn.backward") { chosen = "" }
                    .glassButton()
                    .disabled(chosen.isEmpty)
                    .frame(maxWidth: .infinity)
            }
            .padding()
        }
        .background { Color(.systemBackground).ignoresSafeArea() }
        .sensoryFeedback(.selection, trigger: chosen)
        .modifier(MenuTint())
        .navigationTitle(tr("Arka plan rengi"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ palette: Palette) -> some View {
        let isChosen = palette.id == chosen
        return VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 18)
                .fill(palette.backgroundColor)
                .aspectRatio(0.95, contentMode: .fit)
                .overlay {
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(palette.accentColor ?? .white).frame(width: 40, height: 9)
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 7).fill(palette.cardColor)
                            RoundedRectangle(cornerRadius: 7).fill(palette.cardColor)
                        }
                    }
                    .padding(13)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(isChosen ? palette.accentColor ?? .white : Color.primary.opacity(0.18), lineWidth: isChosen ? 3 : 1)
                }
            HStack(spacing: 4) {
                if isChosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                Text(palette.name).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.footnote.weight(isChosen ? .bold : .medium))
        }
        .contentShape(.rect)
    }
}
