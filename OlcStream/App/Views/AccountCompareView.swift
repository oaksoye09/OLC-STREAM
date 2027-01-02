import StreamCore
import SwiftUI

/// IPTV'lerin izlerken ölçülen hızı, görüntüsü ve takılmaları yan yana, en iyisi başta.
struct AccountCompareView: View {
    static let title = tr("IPTV karşılaştırması")

    @Environment(AppModel.self) private var model
    @State private var history = StreamHistory()
    @State private var asksToClear = false

    private var ranked: [(id: UUID, record: AccountRecord)] {
        AccountRecord.ranked(model.liveAccounts.map { (id: $0.id, record: history.record(of: $0.id)) })
    }

    var body: some View {
        let ranked = self.ranked
        let measured = ranked.filter(\.record.isMeasured).count
        List {
            Section {
                ForEach(ranked, id: \.id) { entry in
                    let name = model.liveAccounts.first { $0.id == entry.id }?.name ?? ""
                    // Karşılaştıracak ikinci hesap ölçülmeden birinci seçilmez.
                    row(name, entry.record, isBest: measured > 1 && entry.id == ranked.first?.id)
                }
            } footer: {
                Text(tr("Kanal izledikçe ölçülür, her IPTV'den en az \(AccountRecord.enough) kanal açılınca karşılaştırılır. Az takılan önde gelir, sonra hızlı açılan, sonra görüntüsü iyi olan."))
            }
            Section {
                Button(tr("Ölçümleri sıfırla"), systemImage: "arrow.counterclockwise") { asksToClear = true }
                    .confirmationDialog(tr("Ölçümler sıfırlansın mı?"), isPresented: $asksToClear, titleVisibility: .visible) {
                        Button(tr("Sıfırla"), role: .destructive) {
                            model.updateStreamHistory { $0.clearRecords() }
                            history = model.streamHistory
                        }
                    }
            }
        }
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { history = model.streamHistory }
    }

    private func row(_ name: String, _ record: AccountRecord, isBest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(name).font(.headline).lineLimit(1)
                Spacer()
                if isBest {
                    Label(tr("En iyisi"), systemImage: "trophy.fill").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                } else if !record.isMeasured {
                    Text(tr("Ölçülüyor")).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top) {
                measure(tr("Açılış"), record.seconds.map { tr("\($0.formatted(.number.precision(.fractionLength(1)))) sn") })
                measure(tr("Görüntü"), record.picture)
                measure(tr("Takılma"), record.opened > 0 ? "\(record.stalls)" : nil)
                measure(tr("Açılmayan"), record.opened + record.failures > 0 ? "\(record.failures)" : nil)
            }
            if record.opened > 0 {
                Text(tr("\(record.opened) kez kanal açıldı")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func measure(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
