import StreamCore
import SwiftUI

/// Hazır yayın akışları: ülkenin anahtarı açılınca adresi kendiliğinden eklenir.
struct GuideCountryPage: View {
    @State private var guide = CustomGuide.shared
    @State private var others: [GuideCountry] = []

    var body: some View {
        Form {
            Section {
                ForEach(GuideCountry.turkish) { GuideCountryRow(country: $0, guide: guide) }
            }
            Section {
                ForEach(others) { GuideCountryRow(country: $0, guide: guide) }
            } footer: {
                Text(tr("Yalnızca izlediğin ülkeleri aç, her ülke yenilemeyi biraz uzatır. Akışlar herkese açık epgshare01.online sitesinden gelir."))
            }
        }
        .navigationTitle(tr("Ülke seç"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let locale = AppLanguage.locale
            others = GuideCountry.others.sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
        }
    }
}

private struct GuideCountryRow: View {
    let country: GuideCountry
    let guide: CustomGuide

    var body: some View {
        let isOn = guide.contains(country)
        Toggle(isOn: Binding(get: { isOn }, set: { value in Task { await guide.set(country, isOn: value) } })) {
            HStack(spacing: 12) {
                Text(country.symbol).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(country.name)
                    if isOn { state }
                }
            }
        }
    }

    @ViewBuilder
    private var state: some View {
        let addresses = country.addresses
        let count = addresses.compactMap { guide.channelCounts[$0] }.max()
        if let count {
            Text(tr("\(count) kanal")).font(.caption).foregroundStyle(.secondary)
        } else if let failure = addresses.compactMap({ guide.failures[$0] }).first {
            Text(failure).font(.caption).foregroundStyle(.red)
        } else {
            Text(tr("İndiriliyor")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
