import StreamCore
import SwiftUI

struct ProfileBadge: View {
    let profile: Profile
    var size: CGFloat = 44

    var body: some View {
        Text(profile.emoji)
            .font(.system(size: size * 0.55))
            .frame(width: size, height: size)
            .background(profile.tint.gradient, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Ayarlar > Profiller.
struct ProfilesView: View {
    @Environment(AppModel.self) private var model
    @State private var profiles = Profiles.shared
    @State private var edited: Profile?
    @AppStorage(Profiles.asksKey) private var asks = false

    var body: some View {
        List {
            Section {
                ForEach(profiles.all) { row($0) }
                Button(tr("Profil ekle"), systemImage: "plus") {
                    edited = Profile(id: UUID(), name: "", emoji: "😎", color: profiles.all.count % Profile.colors.count)
                }
            } footer: {
                Text(tr("Her profilin favorileri ve izledikleri ayrıdır. Hesaplar, ayarlar ve radyo favorileri ortaktır."))
            }
            Section {
                Toggle(tr("Açılışta profil sor"), isOn: $asks)
            } footer: {
                Text(tr("En az iki profil olunca uygulama açılırken kimin izlediğini sorar."))
            }
        }
        .navigationTitle(tr("Profiller"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $edited) { profile in
            ProfileEditor(profile: profile, isNew: !profiles.all.contains { $0.id == profile.id })
                .modifier(MenuTint())
        }
    }

    private func row(_ profile: Profile) -> some View {
        HStack(spacing: 14) {
            Button { model.openProfile(profile.id) } label: {
                HStack(spacing: 14) {
                    ProfileBadge(profile: profile)
                    Text(profile.name).foregroundStyle(Color.primary)
                    Spacer()
                    if profile.id == profiles.activeID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(profile.id == profiles.activeID ? .isSelected : [])
            Button(tr("Düzenle"), systemImage: "pencil") { edited = profile }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 44, height: 44)
        }
    }
}

private struct ProfileEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    let isNew: Bool
    @State private var asksToDelete = false

    private var name: String { profile.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ProfileBadge(profile: profile, size: 96)
                        Spacer()
                    }
                    TextField(tr("Ad"), text: $profile.name).submitLabel(.done)
                }
                Section(tr("Renk")) { colors }
                Section(tr("Simge")) { emojis }
                if !isNew, profile.id != Profile.mainID {
                    Section {
                        Button(tr("Profili sil"), role: .destructive) { asksToDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? tr("Yeni profil") : tr("Profili düzenle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Vazgeç")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Kaydet"), action: save).disabled(name.isEmpty) }
            }
            .confirmationDialog(tr("Profil silinsin mi?"), isPresented: $asksToDelete, titleVisibility: .visible) {
                Button(tr("Profili sil"), role: .destructive) {
                    model.deleteProfile(profile.id)
                    dismiss()
                }
            } message: {
                Text(tr("Bu profilin favorileri ve izledikleri de silinir."))
            }
        }
    }

    private var colors: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Profile.colors.indices, id: \.self) { index in
                Button { profile.color = index } label: {
                    Circle()
                        .fill(Color(uiColor: UIColor(rgb: Profile.colors[index])))
                        .frame(width: 34, height: 34)
                        .padding(4)
                        .overlay { if profile.color == index { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Renk \(index + 1)"))
            }
        }
    }

    private var emojis: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Profile.emojis, id: \.self) { emoji in
                Button { profile.emoji = emoji } label: {
                    Text(emoji)
                        .font(.title)
                        .frame(width: 44, height: 44)
                        .background(profile.emoji == emoji ? Color.primary.opacity(0.15) : .clear, in: .rect(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func save() {
        profile.name = name
        Profiles.shared.save(profile)
        dismiss()
    }
}

/// "Açılışta profil sor" açıkken ilk görünen sayfa.
struct ProfileChooser: View {
    @Environment(AppModel.self) private var model
    @State private var profiles = Profiles.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Text(tr("Kim izliyor?")).font(.largeTitle.bold())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 20)], spacing: 28) {
                    ForEach(profiles.all) { profile in
                        Button {
                            model.openProfile(profile.id)
                            profiles.finishAsking()
                        } label: {
                            VStack(spacing: 10) {
                                ProfileBadge(profile: profile, size: 104)
                                Text(profile.name).font(.headline).lineLimit(1)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 64)
        }
        .background { Color(.systemBackground).ignoresSafeArea() }
        // Seçim yapılırken listeler hazırlanır.
        .task { await model.loadAllIfNeeded() }
    }
}
