import StreamCore
import SwiftUI

/// Maçın yayını üstte, skoru, istatistikleri, tablosu ve kadroları altta.
struct MatchCenterView: View {
    private enum Part: String, CaseIterable, Identifiable {
        case statistics = "İstatistik"
        case table = "Tablolar"
        case today = "Bugün"
        case lineups = "Kadrolar"
        case channels = "Kanallar"
        var id: Self { self }
    }

    @AppStorage(MatchCenterModel.keyName) private var key = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var center: MatchCenterModel
    @State private var sports = SportsModel.shared
    @State private var part = Part.statistics
    private let match: SportsMatch

    init(match: SportsMatch) {
        self.match = match
        _center = State(initialValue: MatchCenterModel(match: match))
    }

    private var certain: [MediaItem] { sports.certainChannels(for: match) }

    private var channels: [MediaItem] {
        var seen = Set<String>()
        let likely = sports.likelyChannels(for: match).prefix(30)
        return (certain + likely).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        List {
            Section { MatchScore(match: match, center: center.center) }
            Section {
                Picker("Bölüm", selection: $part) {
                    ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if part == .channels {
                MatchChannels(channels: channels)
            } else if part == .today {
                today
            } else if key.isEmpty {
                missingKey
            } else {
                if let problem = center.problem { Section { Text(problem).foregroundStyle(.secondary) } }
                content
            }
        }
        .refreshable { await center.refresh(key: key) }
        // Kesin bilinen kanal kendiliğinden açılır, olası kanalı kullanıcı seçer.
        .playsChannelsHere(title: "Maç merkezi", first: match.state() == .playing ? certain.first : nil)
        .task(id: "\(key)\(scenePhase == .active)") {
            if scenePhase == .active { await center.follow(key: key) }
        }
        // Radardaki kartın skoru da bununla yenilenir.
        .onChange(of: center.center, initial: true) { _, new in sports.note(new, for: match) }
        .task(id: "\(part.rawValue)\(center.center == nil)") {
            guard !key.isEmpty else { return }
            if part == .table { await center.loadTable(key: key) }
            if part == .lineups { await center.loadLineups(key: key) }
        }
    }

    private var missingKey: some View {
        Section {
            NavigationLink("Ücretsiz anahtar ekle", value: SportsPage.settings)
        } footer: {
            Text("Canlı skor, istatistik, tablo ve kadrolar Highlightly'den gelir. Ücretsiz anahtarını bir kez eklemen yeterli.")
        }
    }

    @ViewBuilder private var content: some View {
        if center.center == nil, center.isLoading {
            Section { ProgressView().frame(maxWidth: .infinity) }
        } else {
            switch part {
            case .statistics: statistics
            case .table: table
            case .lineups: lineups
            case .today, .channels: EmptyView()
            }
        }
    }

    @ViewBuilder private var statistics: some View {
        let list = center.center?.statistics ?? []
        Section {
            if list.isEmpty { Text("Henüz istatistik yok.").foregroundStyle(.secondary) }
            ForEach(list) { StatisticRow(statistic: $0) }
        }
        events
        let next = sports.matches(in: match.leagueID).filter { $0.state() == .waiting && $0.id != match.id }.prefix(6)
        if !next.isEmpty {
            Section("Sıradaki") { ForEach(Array(next)) { NextMatchRow(match: $0) } }
        }
    }

    @ViewBuilder private var today: some View {
        let list = sports.matches(onDayOf: match.start)
        Section {
            ForEach(list) { DayMatchRow(match: $0, isCurrent: $0.id == match.id) }
        } footer: {
            Text("Spor ayarlarında seçtiğin liglerin o günkü maçları.")
        }
    }

    @ViewBuilder private var events: some View {
        let list = center.center?.events ?? []
        Section("Olay akışı") {
            if list.isEmpty { Text("Henüz gol, kart veya değişiklik yok.").foregroundStyle(.secondary) }
            ForEach(list.reversed()) { EventRow(event: $0) }
        }
    }

    @ViewBuilder private var table: some View {
        if let tables = center.tables {
            if tables.isEmpty { Section { Text("Bu turnuvanın puan tablosu yok.").foregroundStyle(.secondary) } }
            ForEach(tables) { table in
                Section(table.name) {
                    ForEach(table.rows) { row in
                        StandingRow(row: row, isPlaying: row.id == center.center?.homeID || row.id == center.center?.awayID)
                    }
                }
            }
        } else if center.problem == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }
    }

    @ViewBuilder private var lineups: some View {
        if center.lineups.isEmpty {
            Section { Text("Kadrolar maça yaklaşık bir saat kala açıklanır.").foregroundStyle(.secondary) }
        }
        ForEach(center.lineups, id: \.team) { lineup in
            Section(lineup.formation.isEmpty ? lineup.team : "\(lineup.team) (\(lineup.formation))") {
                if lineup.rows.count > 1 {
                    Pitch(rows: lineup.rows).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } else {
                    ForEach(lineup.starters, id: \.self) { PlayerRow(player: $0) }
                }
                if !lineup.substitutes.isEmpty {
                    DisclosureGroup("Yedekler") { ForEach(lineup.substitutes, id: \.self) { PlayerRow(player: $0) } }
                }
            }
        }
    }
}

private struct MatchScore: View {
    let match: SportsMatch
    let center: MatchCenter?

    private var score: String { center?.score ?? match.score ?? "–" }

    private var state: String {
        guard let center else { return MatchText.when(match) }
        let name = Self.states[center.state] ?? center.state
        if let penalties = center.penalties, !penalties.isEmpty { return "\(name) · Penaltılar \(penalties)" }
        if let minute = center.minute, !center.isOver, center.state != "Half time" { return "\(name) · \(minute)'" }
        return name
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(match.league).font(.caption).foregroundStyle(.secondary)
            HStack {
                side(match.home)
                Text(score).font(.largeTitle.bold()).monospacedDigit().fixedSize()
                side(match.away)
            }
            Text(state).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func side(_ side: SportsMatch.Side) -> some View {
        VStack(spacing: 6) {
            TeamBadge(url: side.badge, size: 48)
            Text(side.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    private static let states = [
        "Not started": "Başlamadı", "To be announced": "Saati belli değil", "First half": "İlk yarı", "Second half": "İkinci yarı",
        "Half time": "Devre arası", "Extra time": "Uzatmalar", "Break time": "Ara", "Penalties": "Penaltılar", "Finished": "Bitti",
        "Finished after penalties": "Penaltılarla bitti", "Finished after extra time": "Uzatmada bitti", "Postponed": "Ertelendi",
        "Suspended": "Durduruldu", "Interrupted": "Durduruldu", "Cancelled": "İptal edildi", "Abandoned": "Yarıda kaldı",
        "Awarded": "Hükmen", "In progress": "Oynanıyor", "Unknown": "",
    ]
}

private struct StatisticRow: View {
    let statistic: MatchCenter.Statistic

    var body: some View {
        let total = statistic.home + statistic.away
        VStack(spacing: 6) {
            HStack {
                Text(text(statistic.home)).monospacedDigit().fontWeight(.semibold)
                Spacer()
                Text(Self.names[statistic.name.lowercased()] ?? statistic.name).foregroundStyle(.secondary)
                Spacer()
                Text(text(statistic.away)).monospacedDigit().fontWeight(.semibold)
            }
            .font(.subheadline)
            GeometryReader { space in
                let share = total > 0 ? min(max(statistic.home / total, 0), 1) : 0.5
                HStack(spacing: 3) {
                    Capsule().fill(.cyan).frame(width: max(4, (space.size.width - 3) * share))
                    Capsule().fill(.orange)
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .combine)
    }

    private func text(_ value: Double) -> String {
        statistic.isShare
            ? value.formatted(.percent.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(0...2)))
    }

    private static let names = [
        "possession": "Topla oynama", "ball possession": "Topla oynama", "total shots": "Şut", "shots total": "Şut", "shots": "Şut",
        "shots on target": "İsabetli şut", "shots off target": "İsabetsiz şut", "blocked shots": "Engellenen şut",
        "shots accuracy": "Şut isabeti", "shots within penalty area": "Ceza sahası içinden şut",
        "shots outside penalty area": "Ceza sahası dışından şut", "corners": "Korner", "corner kicks": "Korner", "offsides": "Ofsayt",
        "fouls": "Faul", "yellow cards": "Sarı kart", "red cards": "Kırmızı kart", "goalkeeper saves": "Kurtarış", "saves": "Kurtarış",
        "total passes": "Pas", "passes total": "Pas", "successful passes": "İsabetli pas", "passes accuracy": "Pas isabeti",
        "pass accuracy": "Pas isabeti", "expected goals": "Gol beklentisi", "big chances": "Net pozisyon", "free kicks": "Serbest vuruş",
        "throw-ins": "Taç", "goal kicks": "Aut", "crosses": "Orta", "tackles": "Top kapma", "interceptions": "Pas arası",
    ]
}

private struct EventRow: View {
    let event: MatchCenter.Event

    var body: some View {
        HStack(spacing: 10) {
            if !event.isHome { Spacer(minLength: 40) }
            Text("\(event.minute)'").monospacedDigit().foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.player ?? name).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            if event.isHome { Spacer(minLength: 40) }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private var name: String { Self.names[event.kind] ?? event.kind }

    private var detail: String {
        guard let other = event.other else { return name }
        return event.kind == "Substitution" ? "\(name) · \(other)" : "\(name) · Asist: \(other)"
    }

    private static let names = [
        "Goal": "Gol", "Own Goal": "Kendi kalesine", "Penalty": "Penaltı golü", "Missed Penalty": "Kaçan penaltı",
        "Yellow Card": "Sarı kart", "Red Card": "Kırmızı kart", "Substitution": "Oyuncu değişikliği", "VAR Goal Confirmed": "VAR: Gol geçerli",
        "VAR Goal Cancelled": "VAR: Gol iptal", "VAR Goal Cancelled - Offside": "VAR: Ofsayt, gol iptal", "VAR Penalty": "VAR: Penaltı",
        "VAR Penalty Cancelled": "VAR: Penaltı iptal",
    ]
}

private struct StandingRow: View {
    let row: StandingsTable.Row
    let isPlaying: Bool

    var body: some View {
        HStack {
            Text("\(row.position)").monospacedDigit().foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
            Text(row.name).lineLimit(1)
            Spacer(minLength: 8)
            Text("\(row.played)").monospacedDigit().foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
            Text(row.difference.formatted(.number.sign(strategy: .always(includingZero: false))))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            Text("\(row.points)").monospacedDigit().fontWeight(.semibold).frame(width: 32, alignment: .trailing)
        }
        .font(.subheadline)
        .fontWeight(isPlaying ? .bold : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.position). \(row.name), \(row.played) maç, averaj \(row.difference), \(row.points) puan")
    }
}

/// İlk on bir, sahadaki yerleriyle. Kaleci üstte.
private struct Pitch: View {
    let rows: [[TeamLineup.Player]]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, players in
                HStack(alignment: .top, spacing: 4) {
                    ForEach(players, id: \.self) { spot($0).frame(maxWidth: .infinity) }
                }
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 6)
        .background(Color(red: 0.1, green: 0.42, blue: 0.2), in: .rect(cornerRadius: 14))
    }

    private func spot(_ player: TeamLineup.Player) -> some View {
        VStack(spacing: 4) {
            Text(player.number.map(String.init) ?? "–")
                .font(.footnote.bold().monospacedDigit())
                .foregroundStyle(.black)
                .frame(width: 32, height: 32)
                .background(.orange, in: .circle)
            Text(player.name).font(.caption2.weight(.medium)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NextMatchRow: View {
    let match: SportsMatch

    var body: some View {
        HStack(spacing: 10) {
            TeamBadge(url: match.home.badge, size: 24)
            Text(match.title).lineLimit(1)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(MatchText.when(match)).foregroundStyle(.secondary)
                if let broadcaster = match.broadcasters.first { Text(broadcaster.name).foregroundStyle(.orange) }
            }
            .font(.caption)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct DayMatchRow: View {
    let match: SportsMatch
    let isCurrent: Bool

    var body: some View {
        let score = match.state() == .waiting ? nil : SportsModel.shared.score(of: match)
        HStack(spacing: 8) {
            Text(match.home.name).frame(maxWidth: .infinity, alignment: .trailing)
            if match.hasSides { Text(score ?? MatchText.clock(match.start)).fontWeight(.semibold).monospacedDigit().fixedSize() }
            Text(match.hasSides ? match.away.name : MatchText.clock(match.start)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .fontWeight(isCurrent ? .bold : nil)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

private struct PlayerRow: View {
    let player: TeamLineup.Player

    var body: some View {
        HStack {
            Text(player.number.map(String.init) ?? "").monospacedDigit().foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
            Text(player.name)
        }
    }
}

/// Dokununca kanal aynı sayfada, üstte açılır.
private struct MatchChannels: View {
    @Environment(AppModel.self) private var model
    @Environment(\.opensChannelHere) private var open
    @Environment(\.channelHere) private var current
    let channels: [MediaItem]

    var body: some View {
        Section {
            if channels.isEmpty { Text("Kanal bulunamadı. Maçın sayfasından kendin ekleyebilirsin.").foregroundStyle(.secondary) }
            ForEach(channels) { channel in
                Button { open?(channel) } label: {
                    HStack(spacing: 12) {
                        Artwork(item: channel).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(channel.name)
                            Text(model.sourceNames(of: channel).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if channel.id == current { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Spor ayarlarındaki anahtar alanı.
struct MatchCenterKey: View {
    @AppStorage(MatchCenterModel.keyName) private var saved = ""
    @State private var key = ""

    private var typed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            SecureField("Highlightly anahtarı", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Kaydet") { saved = typed }.disabled(typed == saved)
            Link("Ücretsiz anahtar al", destination: URL(string: "https://highlightly.net/login")!)
        } header: {
            Text("Maç merkezi")
        } footer: {
            Text("Futbol maçlarında canlı skor, istatistik, tablo ve kadro gösterir. Ücretsiz üyelikte günde 100 istek hakkın olur. Skor maç sayfası açıkken üç dakikada bir yenilenir.")
        }
        .onAppear { key = saved }
    }
}
