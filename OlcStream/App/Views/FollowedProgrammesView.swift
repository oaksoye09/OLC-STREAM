import StreamCore
import SwiftUI

/// "Takip ettiklerim": adı yazılan programlar başlamadan beş dakika önce haber verir.
struct FollowedProgrammesView: View {
    @Environment(AppModel.self) private var model
    @Environment(Notifier.self) private var notifier
    @State private var name = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField(tr("Program veya takım adı"), text: $name).submitLabel(.done).onSubmit(add)
                    Button(tr("Ekle"), systemImage: "plus.circle.fill", action: add)
                        .labelStyle(.iconOnly)
                        .disabled(name.trimmingCharacters(in: .whitespaces).count < 2)
                }
                ForEach(notifier.followed, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        for name in offsets.map({ notifier.followed[$0] }) { notifier.unfollow(name) }
                    }
                if notifier.isDenied { Link(tr("Bildirim iznini aç"), destination: URL(string: UIApplication.openSettingsURLString)!) }
            } footer: {
                Text(tr("Örnek: Galatasaray, Ana Haber, Survivor. Takımda gs, fb, bjk, ts de yazılır. Başlamadan 5 dakika önce haber verir. Silmek için sola kaydır."))
            }
            if !notifier.followed.isEmpty {
                Section {
                    if notifier.isScanning {
                        ProgressView(tr("Yayın akışına bakılıyor…"))
                    } else if notifier.upcoming.isEmpty {
                        Text(tr("Yakında başlayan yok.")).foregroundStyle(.secondary)
                    }
                    ForEach(notifier.upcoming) { match in
                        NavigationLink(value: match.channel) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(match.programme.title)
                                Text("\(match.programme.start.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.locale))) · \(match.channel.name)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(tr("Yaklaşanlar"))
                } footer: {
                    Text(tr("Favorilerin, son izlediklerin, spor ve ulusal kanalların akışına bakılır. IPTV'ler çoğu zaman yalnızca sıradaki birkaç programı verdiği için, bildirim gelsin diye uygulamayı arada bir açman gerekir."))
                }
            }
        }
        .navigationTitle(tr("Takip ettiklerim"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: notifier.followed) {
            await model.loadIfNeeded(.live)
            await notifier.scanProgrammes(model)
        }
        .refreshable { await notifier.scanProgrammes(model) }
    }

    private func add() {
        let wanted = name
        name = ""
        Task { await notifier.follow(wanted) }
    }
}
