import StreamCore
import SwiftUI

/// Spor radarından açılan sayfalar. Aynı yığında hepsi değerle açılır.
enum SportsPage: Hashable {
    case match(SportsMatch)
    case center(SportsMatch)
    case team(SportsTeam)
    case league(SportsLeague)
    case picker, settings, leagues, others
}

/// Spor sekmesi: favori takımların maçları, son sonuçlar, ligler ve takvimdeki maçlar.
struct SportsView: View {
    @AppStorage(MatchCenterModel.keyName) private var scoreKey = ""
    @Environment(AppModel.self) private var model
    @Environment(Notifier.self) private var notifier
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabVisible) private var isTabVisible
    @State private var sports = SportsModel.shared
    @State private var phone = PhoneCalendar()
    @State private var calendarMatches: [PhoneCalendar.MatchEntry] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    nextRow
                    favoriteRow
                    resultRow
                    VStack(alignment: .leading, spacing: 12) {
                        heading(tr("Spora göre göz at"))
                        kindRow
                    }
                    liveRow
                    todayRow
                    otherRow
                    leagueRow
                    calendarSection
                    Text(scoreKey.isEmpty ? tr("Maçlar ve sonuçlar: TheSportsDB. Canlı skor için Spor ayarlarına Maç merkezi anahtarını ekle.") : tr("Maçlar ve sonuçlar: TheSportsDB. Canlı skor: Highlightly."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .refreshable { await sports.refresh(isForced: true) }
            .weatherOnTop()
            .navigationTitle(tr("Spor radarı"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: SportsPage.settings) { Label(tr("Spor ayarları"), systemImage: "slider.horizontal.3") }
                }
            }
            .sportsDestinations()
            .mediaDestinations()
        }
        .task(id: "\(isTabVisible)-\(scenePhase == .active)") {
            guard isTabVisible, scenePhase == .active else { return }
            await sports.refresh()
            await sports.findChannels(in: model)
            await notifier.scheduleMatches()
        }
        .task(id: "skor-\(isTabVisible)-\(scenePhase == .active)") {
            guard isTabVisible, scenePhase == .active else { return }
            await sports.followScores()
        }
        .onChange(of: sports.teams, initial: true) { loadCalendar() }
        .onChange(of: isTabVisible) { if isTabVisible { loadCalendar() } }
        .safeAreaInset(edge: .bottom) { RadioBar() }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.title2.bold()).padding(.horizontal).accessibilityAddTraits(.isHeader)
    }

    private func row(_ matches: [SportsMatch], isFeatured: Bool = false) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(matches) { MatchTile(match: $0, isFeatured: isFeatured) }
            }
            .padding(.horizontal)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var nextRow: some View {
        let matches = Array(sports.nextMatches.prefix(8))
        if !matches.isEmpty {
            row(matches, isFeatured: true)
        } else if sports.teams.isEmpty {
            NavigationLink(value: SportsPage.picker) {
                VStack(spacing: 10) {
                    Image(systemName: "sportscourt.fill").font(.largeTitle).foregroundStyle(.tint)
                    Text(tr("Favori takımını seç")).font(.headline)
                    Text(tr("Sıradaki maçları ve son sonuçları burada görünür.")).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color(.secondarySystemGroupedBackground))
                .cardShape(26)
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
        }
    }

    private var favoriteRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Favori takımlar"))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    NavigationLink(value: SportsPage.picker) {
                        VStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.tint)
                                .frame(width: 72, height: 72)
                                .background(.tint.opacity(0.18), in: .circle)
                            Text(tr("Takım ekle")).font(.caption)
                        }
                    }
                    ForEach(sports.teams) { team in
                        NavigationLink(value: SportsPage.team(team)) { TeamCircle(team: team) }
                            .contextMenu {
                                Button(tr("Favorilerden çıkar"), systemImage: "star.slash", role: .destructive) { sports.toggle(team) }
                            }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private var resultRow: some View {
        let results = sports.results
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(tr("Son sonuçlar"))
                row(results)
            }
        }
    }

    private var leagueRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Lige göre göz at"))
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(sports.leagues.compactMap(SportsLeague.known)) { league in
                        NavigationLink(value: SportsPage.league(league)) {
                            Label(league.name, systemImage: league.kind.symbol)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .foregroundStyle(.white)
                                .background(MatchColors.sport(league.kind), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// Seçilen spor dalı "Bugün canlıda" ve öteki maçları süzer.
    private var kindRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                NavigationLink(value: SportsPage.leagues) { Label(tr("Sporlar ve ligler"), systemImage: "checklist") }
                    .glassButton(isLit: false)
                Button(tr("Hepsi")) { sports.kind = nil }.glassButton(isLit: sports.kind == nil)
                ForEach(shownKinds) { kind in
                    Button { sports.kind = kind } label: {
                        Label(kind.name, systemImage: kind.symbol)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .background(MatchColors.sport(kind), in: .capsule)
                            .overlay { Capsule().strokeBorder(.white, lineWidth: sports.kind == kind ? 2 : 0) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sports.kind == kind ? .isSelected : [])
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    /// Yalnızca açık ligi olan dallar.
    private var shownKinds: [SportsKind] {
        SportsKind.allCases.filter { kind in sports.leagues.contains { SportsLeague.known($0)?.kind == kind } }
    }

    @ViewBuilder private var liveRow: some View {
        let playing = sports.playing
        if !playing.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(tr("Şu an canlı"))
                row(playing)
            }
        }
    }

    /// Önümüzdeki 24 saatin maçları, tek bakışta.
    @ViewBuilder private var todayRow: some View {
        let today = sports.today
        if !today.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(tr("Bugün canlıda"))
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(today) { match in
                            NavigationLink(value: SportsPage.match(match)) { TodayCard(match: match) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder private var otherRow: some View {
        let others = sports.others
        if !others.isEmpty {
            let later = Array(sports.upcoming.prefix(12))
            VStack(alignment: .leading, spacing: 12) {
                if !later.isEmpty {
                    heading(tr("Kaçırma"))
                    row(later)
                }
                NavigationLink(value: SportsPage.others) {
                    HStack {
                        Label(tr("Diğer maçlar"), systemImage: "list.bullet")
                        Spacer()
                        Text("\(others.count)").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .cardShape()
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
        } else if sports.isLoading {
            ProgressView(tr("Maçlara bakılıyor…")).frame(maxWidth: .infinity)
        } else if sports.hasFailed {
            Text(tr("Maç listesi alınamadı. Yenilemek için aşağı çek."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
        }
    }

    // MARK: - Takvim

    private func loadCalendar() {
        phone.refreshStatus()
        Task { calendarMatches = await phone.matches(teams: sports.teams) }
    }

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Takvimindeki maçlar"))
            VStack(alignment: .leading, spacing: 0) {
                if phone.isAllowed {
                    if calendarMatches.isEmpty {
                        Text(tr("Önümüzdeki iki ayda takviminde maç yok.")).foregroundStyle(.secondary).padding()
                    }
                    ForEach(calendarMatches.prefix(15)) { match in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(match.title).font(.headline)
                            Text("\(MatchText.day(match.start))\(match.isAllDay ? "" : " \(MatchText.clock(match.start))") · \(match.calendar)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                    }
                } else if phone.canAsk {
                    Button(tr("iPhone takvimine izin ver"), systemImage: "calendar.badge.plus") {
                        Task {
                            await phone.ask()
                            loadCalendar()
                        }
                    }
                    .padding()
                } else if let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link(tr("Takvim iznini aç"), destination: settings).padding()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .cardShape()
            .padding(.horizontal)
        }
    }
}

// MARK: - Ortak parçalar

extension View {
    /// `SportsPage` bağlantılarını açan yığının köküne konur.
    func sportsDestinations() -> some View {
        navigationDestination(for: SportsPage.self) { page in
            switch page {
            case .match(let match): MatchView(match: match)
            case .center(let match): MatchCenterView(match: match)
            case .team(let team): TeamView(team: team)
            case .league(let league): LeagueView(league: league)
            case .picker: TeamPicker()
            case .settings: SportsSettingsView()
            case .leagues: LeaguePicker()
            case .others: MatchList(title: tr("Diğer maçlar"), matches: SportsModel.shared.others)
            }
        }
    }
}

/// Maç kartı ve altında onu veren kanal. Kanala dokununca yayın açılır.
struct MatchTile: View {
    let match: SportsMatch
    /// Favori takımın sıradaki maçları biraz daha büyüktür, adı kartın içinde yazar.
    var isFeatured = false

    private var width: CGFloat { isFeatured ? 225 : 165 }

    @Environment(AppModel.self) private var model

    var body: some View {
        let channels = SportsModel.shared.certainChannels(for: match)
        let isOpen = [.waiting, .playing].contains(match.state())
        VStack(alignment: .leading, spacing: 5) {
            NavigationLink(value: SportsPage.match(match)) {
                VStack(alignment: .leading, spacing: 5) {
                    if isFeatured {
                        MatchCard(match: match, isCompact: true)
                    } else {
                        SmallMatchCard(match: match)
                        Text(match.title).font(.footnote.weight(.semibold)).lineLimit(1)
                        Text(match.league).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(width: width, alignment: .leading)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            if isOpen { ChannelCount(certain: channels.count, likely: SportsModel.shared.likelyChannels[match.leagueID]?.count ?? 0) }
            if let channel = channels.first {
                NavigationLink(value: channel) {
                    HStack(spacing: 6) {
                        Artwork(item: channel).frame(width: 22, height: 22).clipShape(.rect(cornerRadius: 5))
                        ChannelAndSource(name: channel.name, sources: model.sourceNames(of: channel))
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill").foregroundStyle(.tint)
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .frame(width: width, height: 44)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cardShape(10)
                    .contentShape(.rect)
                }
                .accessibilityLabel(tr("\(channel.name) kanalını aç"))
            } else if isOpen, !match.broadcasters.isEmpty {
                ForEach(match.broadcasters, id: \.name) { LikelyChannelRow(match: match, broadcaster: $0, width: width) }
            } else if !match.broadcasters.isEmpty {
                Label(tr("Olası: \(match.broadcasters.map(\.name).joined(separator: ", "))"), systemImage: "tv")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Maçı verebilecek bir kanal. Tek kanallı yayıncı hemen açılır, numaralı kanalları olan maçın sayfasındaki listeye gider.
private struct LikelyChannelRow: View {
    let match: SportsMatch
    let broadcaster: Broadcaster
    let width: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        let (channel, isExact) = SportsModel.shared.channel(of: broadcaster, for: match)
        if let channel, isExact {
            NavigationLink(value: channel) { row(channel, name: channel.name, symbol: "play.fill") }.accessibilityLabel(tr("\(channel.name) kanalını aç"))
        } else {
            NavigationLink(value: SportsPage.match(match)) { row(channel, name: broadcaster.name, symbol: "chevron.right") }
                .accessibilityLabel(tr("Olası kanal: \(broadcaster.name)"))
        }
    }

    private func row(_ channel: MediaItem?, name: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            if let channel {
                Artwork(item: channel).frame(width: 22, height: 22).clipShape(.rect(cornerRadius: 5))
            } else {
                Image(systemName: "tv").foregroundStyle(.secondary).frame(width: 22)
            }
            ChannelAndSource(name: tr("Olası: \(name)"), sources: channel.map { model.sourceNames(of: $0) } ?? [])
            Spacer(minLength: 0)
            Image(systemName: symbol).foregroundStyle(.tint)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .frame(width: width, height: 44)
        .background(Color(.secondarySystemGroupedBackground))
        .cardShape(10)
        .contentShape(.rect)
    }
}

/// Kanalın adı ve altında hangi IPTV'de olduğu.
private struct ChannelAndSource: View {
    let name: String
    let sources: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).lineLimit(1).minimumScaleFactor(0.8)
            if !sources.isEmpty { Text(sources.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

/// "21 kanal mevcut" yeşil, "153 olası kanal" turuncu.
private struct ChannelCount: View {
    let certain: Int
    let likely: Int

    var body: some View {
        if certain + likely > 0 {
            Label(certain > 0 ? tr("\(certain) kanal mevcut") : tr("\(likely) olası kanal"), systemImage: "tv.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(certain > 0 ? .green : .orange)
        }
    }
}

/// "Bugün canlıda" sırasının küçük kartı.
private struct TodayCard: View {
    let match: SportsMatch

    var body: some View {
        let isPlaying = match.state() == .playing
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: match.kind.symbol).font(.footnote)
                Spacer()
                Text(isPlaying ? "CANLI" : match.hasClock ? MatchText.clock(match.start) : MatchText.day(match.start))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isPlaying ? .white : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(isPlaying ? AnyShapeStyle(.red) : AnyShapeStyle(.quaternary), in: .capsule)
            }
            Text(match.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(match.round > 0 && match.round < 60 ? tr("\(match.league) · \(match.round). hafta") : match.league)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(12)
        .frame(width: 210)
        .background(Color(.secondarySystemGroupedBackground))
        .cardShape(16)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

enum MatchText {
    private static var turkish: Locale { AppLanguage.locale }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return tr("Bugün") }
        if calendar.isDateInTomorrow(date) { return tr("Yarın") }
        if calendar.isDateInYesterday(date) { return tr("Dün") }
        return date.formatted(Date.FormatStyle(locale: turkish).day().month(.abbreviated).weekday(.abbreviated))
    }

    static func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: turkish).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    /// Süren maçta "CANLI", skor biliniyorsa dakikayla.
    @MainActor
    static func live(_ match: SportsMatch) -> String {
        guard match.state() == .playing else { return when(match) }
        guard let minute = SportsModel.shared.live[match.id]?.minute else { return "CANLI" }
        return "CANLI \(minute)'"
    }

    static func when(_ match: SportsMatch) -> String {
        switch match.state() {
        case .waiting: match.hasClock ? "\(day(match.start)) \(clock(match.start))" : day(match.start)
        case .playing: tr("Canlı")
        case .finished: day(match.start)
        case .postponed: tr("Ertelendi")
        }
    }
}

enum MatchColors {
    static func sport(_ kind: SportsKind) -> Color {
        switch kind {
        case .football: Color(red: 0.13, green: 0.42, blue: 0.26)
        case .basketball: Color(red: 0.6, green: 0.33, blue: 0.13)
        case .motor: Color(red: 0.6, green: 0.12, blue: 0.14)
        case .tennis: Color(red: 0.36, green: 0.44, blue: 0.1)
        }
    }

    /// Takımın kendi rengi. Beyaz yazı okunsun diye biraz koyulaşır.
    @MainActor
    static func team(_ id: String) -> Color? {
        guard let text = SportsModel.shared.teams.first(where: { $0.id == id })?.color, text.hasPrefix("#"),
            let code = Int(text.dropFirst(), radix: 16)
        else { return nil }
        let red = Double((code >> 16) & 0xFF) / 255
        let green = Double((code >> 8) & 0xFF) / 255
        let blue = Double(code & 0xFF) / 255
        return Color(red: red * 0.75, green: green * 0.75, blue: blue * 0.75)
    }

    @MainActor
    static func card(_ match: SportsMatch) -> [Color] {
        let end = Color(red: 0.08, green: 0.13, blue: 0.3)
        let base = sport(match.kind)
        return [team(match.home.id) ?? base, team(match.away.id) ?? end]
    }
}

struct TeamBadge: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        // Kaynak küçük boyunu da verir, büyük resim indirilmez.
        AsyncImage(url: url.flatMap { URL(string: $0.absoluteString + "/small") }) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "shield.lefthalf.filled").resizable().scaledToFit().padding(size * 0.12).foregroundStyle(.secondary)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct TeamCircle: View {
    let team: SportsTeam
    var isChosen = false

    var body: some View {
        VStack(spacing: 8) {
            TeamBadge(url: team.badge, size: 48)
                .frame(width: 72, height: 72)
                .background(.fill.tertiary, in: .circle)
                .overlay { if isChosen { Circle().strokeBorder(.tint, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    if isChosen { Image(systemName: "star.circle.fill").font(.title3).foregroundStyle(.white, .orange) }
                }
            Text(team.name).font(.caption).lineLimit(2).multilineTextAlignment(.center).frame(width: 86)
        }
        .contentShape(.rect)
    }
}

/// Yatay sıralardaki küçük kart. Maçın adı ve ligi kartın altında yazar.
private struct SmallMatchCard: View {
    let match: SportsMatch

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(MatchText.live(match))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(match.state() == .playing ? Color.red : .black.opacity(0.35), in: .capsule)
                Spacer(minLength: 0)
                if match.state() == .finished {
                    Text("MS")
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.green.opacity(0.7), in: .capsule)
                        .accessibilityLabel(tr("Maç sonucu"))
                }
            }
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if match.hasSides {
                HStack(spacing: 4) {
                    TeamBadge(url: match.home.badge, size: 38).frame(maxWidth: .infinity)
                    middle
                    TeamBadge(url: match.away.badge, size: 38).frame(maxWidth: .infinity)
                }
            } else {
                Image(systemName: match.kind.symbol).font(.system(size: 28)).frame(height: 38)
            }
            Spacer(minLength: 4)
        }
        .foregroundStyle(.white)
        .padding(8)
        .frame(width: 165, height: 98)
        .background(LinearGradient(colors: MatchColors.card(match), startPoint: .topLeading, endPoint: .bottomTrailing))
        .cardShape(12)
    }

    @ViewBuilder private var middle: some View {
        if match.state() != .waiting, let score = SportsModel.shared.score(of: match) {
            Text(score).font(.title3.bold()).monospacedDigit().fixedSize()
        } else {
            Text("–").font(.headline).opacity(0.7)
        }
    }
}

/// Maç sayfasının başındaki büyük kart. `isCompact`, Spor radarının en üstündeki boyudur.
private struct MatchCard: View {
    let match: SportsMatch
    var isCompact = false

    var body: some View {
        VStack(spacing: isCompact ? 8 : 14) {
            HStack(alignment: .top) {
                Text(MatchText.live(match))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(match.state() == .playing ? Color.red : .black.opacity(0.35), in: .capsule)
                Spacer(minLength: 4)
                Text(match.league).padding(.vertical, 5).opacity(0.9)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if match.hasSides {
                HStack {
                    TeamBadge(url: match.home.badge, size: isCompact ? 56 : 72).frame(maxWidth: .infinity)
                    middle
                    TeamBadge(url: match.away.badge, size: isCompact ? 56 : 72).frame(maxWidth: .infinity)
                }
            } else {
                Image(systemName: match.kind.symbol).font(.system(size: isCompact ? 36 : 48)).frame(height: isCompact ? 56 : 72)
            }
            Text(match.title)
                .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                .multilineTextAlignment(.center)
                .lineLimit(isCompact ? 1 : 2, reservesSpace: true)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .padding(isCompact ? 10 : 14)
        .frame(width: isCompact ? 225 : 300)
        .background(LinearGradient(colors: MatchColors.card(match), startPoint: .topLeading, endPoint: .bottomTrailing))
        .cardShape(22)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var middle: some View {
        if match.state() != .waiting, let score = SportsModel.shared.score(of: match) {
            Text(score).font(.title.bold()).monospacedDigit().fixedSize()
        } else {
            Text("–").font(.title2.bold()).opacity(0.7)
        }
    }
}

private struct MatchRow: View {
    let match: SportsMatch

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if match.hasSides {
                    side(match.home)
                    side(match.away)
                } else {
                    Label(match.title, systemImage: match.kind.symbol).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(MatchText.when(match)).font(.subheadline.weight(.medium))
                Text(match.league).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func side(_ side: SportsMatch.Side) -> some View {
        HStack(spacing: 8) {
            TeamBadge(url: side.badge, size: 24)
            Text(side.name).lineLimit(1)
            if match.state() != .waiting, let score = side.score { Text("\(score)").bold().monospacedDigit() }
        }
    }
}

// MARK: - Sayfalar

private struct MatchList: View {
    let title: String
    let matches: [SportsMatch]

    private var days: [(day: Date, matches: [SportsMatch])] {
        Dictionary(grouping: matches) { Calendar.current.startOfDay(for: $0.start) }
            .sorted { $0.key < $1.key }
            .map { (day: $0.key, matches: $0.value) }
    }

    var body: some View {
        List {
            ForEach(days, id: \.day) { day in
                Section(MatchText.day(day.day)) {
                    ForEach(day.matches) { match in
                        NavigationLink(value: SportsPage.match(match)) { MatchRow(match: match) }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Bir takımın ya da ligin bilinen maçları: önce sıradakiler, sonra sonuçlar.
private struct MatchSections: View {
    let matches: [SportsMatch]

    var body: some View {
        let next = matches.filter { [.waiting, .playing, .postponed].contains($0.state()) }
        let finished = Array(matches.filter { $0.state() == .finished }.reversed())
        if !next.isEmpty {
            Section(tr("Sıradaki maçlar")) {
                ForEach(next) { match in NavigationLink(value: SportsPage.match(match)) { MatchRow(match: match) } }
            }
        }
        if !finished.isEmpty {
            Section(tr("Sonuçlar")) {
                ForEach(finished) { match in NavigationLink(value: SportsPage.match(match)) { MatchRow(match: match) } }
            }
        }
    }
}

private struct TeamView: View {
    let team: SportsTeam
    @State private var sports = SportsModel.shared

    var body: some View {
        let isFavorite = sports.isFavorite(team)
        List {
            Section {
                HStack(spacing: 16) {
                    TeamBadge(url: team.badge, size: 64)
                    Text(team.name).font(.title2.bold())
                }
                Button(isFavorite ? tr("Favorilerden çıkar") : tr("Favorilere ekle"), systemImage: isFavorite ? "star.slash" : "star") {
                    sports.toggle(team)
                }
            }
            if isFavorite { MatchReminder() }
            MatchSections(matches: sports.matches(of: team))
        }
        .navigationTitle(team.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LeagueView: View {
    let league: SportsLeague
    @State private var sports = SportsModel.shared
    @State private var isLoading = true

    var body: some View {
        let matches = sports.matches(in: league.id)
        List { MatchSections(matches: matches) }
            .overlay {
                if matches.isEmpty {
                    if isLoading {
                        ProgressView()
                    } else {
                        ContentUnavailableView(tr("Maç bulunamadı"), systemImage: "sportscourt", description: Text(tr("Yenilemek için aşağı çek.")))
                    }
                }
            }
            .navigationTitle(league.name)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await sports.load(league: league.id)
                isLoading = false
            }
            .refreshable { await sports.load(league: league.id, isForced: true) }
    }
}

/// Maçın saati ve yayın akışında onu gösteren kanallar.
struct MatchView: View {
    @Environment(AppModel.self) private var model
    let match: SportsMatch
    @Environment(Notifier.self) private var notifier
    @State private var sports = SportsModel.shared

    @State private var addsChannel = false

    private var isNear: Bool { SportsModel.isNear(match) }

    var body: some View {
        List {
            Section {
                MatchCard(match: match)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if match.kind == .football, match.hasSides {
                Section {
                    NavigationLink(value: SportsPage.center(match)) { Label(tr("Maç merkezi"), systemImage: "sportscourt") }
                }
            }
            if match.state() == .waiting {
                let reminds = notifier.reminds(match)
                Section {
                    Button(reminds ? tr("Hatırlatma açık") : tr("Hatırlat"), systemImage: reminds ? "bell.fill" : "bell") {
                        Task { await notifier.toggleReminder(match) }
                    }
                    // Favori takımın hatırlatması Spor ayarlarından kapanır.
                    .disabled(reminds && !notifier.remindedMatches.contains { $0.id == match.id })
                } footer: {
                    Text(tr("Bildirim maçtan \(notifier.matchLead.title.lowercased(with: AppLanguage.locale)) gelir."))
                }
            }
            if [.waiting, .playing].contains(match.state()) { channelSections }
        }
        .navigationTitle(match.league)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await sports.loadStations(of: match)
            await sports.findChannels(in: model, also: match)
        }
        .sheet(isPresented: $addsChannel) { MatchChannelPicker(match: match) }
    }

    @ViewBuilder private var channelSections: some View {
        let own = sports.ownChannels[match.id] ?? []
        Section {
            ForEach(own) { channel in
                row(channel, detail: nil)
                    .swipeActions { Button(tr("Çıkar"), systemImage: "trash", role: .destructive) { sports.toggle(channel, for: match) } }
            }
            Button(tr("Kanal ekle"), systemImage: "plus") { addsChannel = true }
        } header: {
            if !own.isEmpty { Text(tr("Eklediğin kanallar")) }
        } footer: {
            Text(tr("Maçın hangi kanalda olduğunu biliyorsan ekle, maç kartında görünür. Çıkarmak için sola kaydır."))
        }
        let certain = sports.channels[match.id] ?? []
        if !certain.isEmpty {
            Section(tr("\(certain.count) kanal mevcut")) {
                ForEach(certain) { found in
                    row(found.channel, detail: "\(MatchText.clock(found.programme.start)) \(found.programme.title)")
                }
            }
        } else if isNear, sports.isFindingChannels {
            Section { ProgressView(tr("Kanallarına bakılıyor…")) }
        }
        let known = Set(certain.map(\.channel.id))
        let likely = sports.likelyChannels(for: match).filter { !known.contains($0.id) }
        broadcasterSection
        if !match.broadcasters.isEmpty || !likely.isEmpty {
            Section {
                if likely.isEmpty, certain.isEmpty { Text(tr("Hesaplarında bu yayıncının kanalı bulunamadı.")).foregroundStyle(.secondary) }
                ForEach(likely.prefix(30)) { row($0, detail: nil) }
            } header: {
                Text(likely.isEmpty ? tr("Olası kanallar") : tr("Olası kanallar (\(likely.count))"))
            } footer: {
                Text(tr("Kesin kanal, maça birkaç saat kala yayın akışında çıkınca üstte görünür."))
            }
        }
    }

    /// Maçı veren kanalların adları, hesapta olsun olmasın.
    @ViewBuilder private var broadcasterSection: some View {
        let stations = (sports.stations[match.id] ?? []).map { $0.country.isEmpty ? $0.name : "\($0.name) (\($0.country))" }
        let names = match.broadcasters.map(\.name) + stations + match.foreignBroadcasters.map(\.name)
        if !names.isEmpty {
            Section(tr("Eşleşen yayıncılar")) {
                Text(names.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Kanalın adı ve bulunduğu IPTV hesapları.
    private func row(_ channel: MediaItem, detail: String?) -> some View {
        NavigationLink(value: channel) {
            HStack(spacing: 12) {
                Artwork(item: channel).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name)
                    let sources = model.sourceNames(of: channel)
                    if !sources.isEmpty { Text(sources.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }
}

/// Lig seçilince takımları gelir, dokununca favori olur. Öteki takımlar aramayla bulunur.
struct TeamPicker: View {
    @State private var sports = SportsModel.shared
    @State private var league = SportsLeague.all[0]
    @State private var query = ""
    @State private var found: [SportsTeam]?
    @State private var isLoading = false
    @State private var asksReminder = false
    @Environment(Notifier.self) private var notifier

    private var isSearching: Bool { query.trimmingCharacters(in: .whitespaces).count >= 3 }

    var body: some View {
        let teams = isSearching ? found ?? [] : sports.teams(in: league.id)
        ScrollView {
            VStack(spacing: 20) {
                if !isSearching { chips }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12, alignment: .top)], spacing: 20) {
                    ForEach(teams) { team in
                        Button { sports.toggle(team) } label: { TeamCircle(team: team, isChosen: sports.isFavorite(team)) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(sports.isFavorite(team) ? .isSelected : [])
                    }
                }
                .padding(.horizontal)
                .sensoryFeedback(.impact, trigger: sports.teams)
                if teams.isEmpty {
                    if isLoading {
                        ProgressView()
                    } else {
                        Text(isSearching ? tr("Takım bulunamadı.") : tr("Takımlar alınamadı. Adıyla arayabilirsin.")).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical)
        }
        .topSearch(text: $query, prompt: tr("Takım ara"))
        .onChange(of: sports.teams.count) { old, new in
            if old == 0, new == 1, !(notifier.isEnabled && notifier.announcesMatches) { asksReminder = true }
        }
        .alert(tr("Maç yaklaşınca bildirim gelsin mi?"), isPresented: $asksReminder) {
            Button(tr("Evet")) { Task { await notifier.remindMatches(true) } }
            Button(tr("Hayır"), role: .cancel) {}
        } message: {
            Text(tr("Maçtan \(notifier.matchLead.title.lowercased(with: AppLanguage.locale)) haber verir. Süreyi Spor ayarlarından değiştirebilirsin."))
        }
        .navigationTitle(tr("Takım ekle"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: league) {
            guard sports.teams(in: league.id).isEmpty else { return }
            isLoading = true
            await sports.load(league: league.id, isForced: true)
            if !Task.isCancelled { isLoading = false }
        }
        .task(id: query) {
            found = nil
            guard isSearching else { return }
            isLoading = true
            // Yazma bitmeden sorulmaz.
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            let teams = try? await SportsDirectory(http: URLSessionFetcher()).teams(named: query.trimmingCharacters(in: .whitespaces))
            guard !Task.isCancelled else { return }
            found = teams ?? []
            isLoading = false
        }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SportsLeague.all.filter(\.hasTeams)) { item in
                    Button(item.name) { league = item }.glassButton(isLit: item == league)
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }
}

/// Favori takımların maçlarından önce gelen bildirim.
private struct MatchReminder: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        @Bindable var notifier = notifier
        Section {
            Toggle(tr("Maç hatırlatması"), isOn: Binding(get: { notifier.isEnabled && notifier.announcesMatches }, set: { isOn in Task { await notifier.remindMatches(isOn) } }))
            if notifier.isEnabled, notifier.announcesMatches {
                Picker(tr("Ne zaman"), selection: $notifier.matchLead) {
                    ForEach(Notifier.RainLead.allCases) { Text($0.title).tag($0) }
                }
            }
            if notifier.isDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                Link(tr("Bildirim iznini aç"), destination: settings)
            }
        } footer: {
            Text(tr("Yalnızca favori takımlarının maçları için gelir."))
        }
    }
}

private struct SportsSettingsView: View {
    @State private var sports = SportsModel.shared

    var body: some View {
        List {
            MatchReminder()
            Section {
                NavigationLink(value: SportsPage.leagues) {
                    LabeledContent(tr("Sporlar ve ligler"), value: tr("\(sports.leagues.count) açık"))
                }
            }
            MatchCenterKey()
        }
        .navigationTitle(tr("Spor ayarları"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Spor sayfasında maçı görünecek ligler.
struct LeaguePicker: View {
    @State private var sports = SportsModel.shared

    var body: some View {
        let chosen = Set(sports.leagues)
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(SportsLeague.Preset.allCases) { preset in
                            let isChosen = chosen == Set(preset.leagues)
                            Button { sports.setLeagues(preset.leagues) } label: {
                                Label(preset.shownValue, systemImage: isChosen ? "checkmark.circle.fill" : "circle")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(.fill.tertiary, in: .rect(cornerRadius: 14))
                            }
                            .accessibilityAddTraits(isChosen ? .isSelected : [])
                        }
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                Text(tr("Favori takımının maçları, ligi kapalı olsa da görünür. Çok lig açıkken bütün maçların gelmesi birkaç dakika sürebilir."))
            }
            ForEach([SportsKind.football, .basketball, .tennis, .motor]) { kind in
                sport(kind, chosen)
                let groups = SportsGroup.allCases.filter { $0.leagues.first?.kind == kind }
                ForEach(groups) { group in
                    Section {
                        ForEach(group.leagues) { league in
                            let isChosen = chosen.contains(league.id)
                            Button { set([league.id], !isChosen) } label: { row(league.name, isChosen: isChosen) }
                        }
                    } header: {
                        if groups.count > 1 { Text(group.shownValue) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .navigationTitle(tr("Sporlar ve ligler"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Dokununca o sporun bütün liglerini açar, hepsi açıksa kapatır.
    private func sport(_ kind: SportsKind, _ chosen: Set<String>) -> some View {
        let all = SportsLeague.all.filter { $0.kind == kind }.map(\.id)
        let count = all.count { chosen.contains($0) }
        return Section {
            Button { set(all, count < all.count) } label: {
                HStack(spacing: 12) {
                    Image(systemName: count == all.count ? "checkmark.circle.fill" : count > 0 ? "minus.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    Label(kind.name, systemImage: kind.symbol).font(.headline)
                    Spacer()
                    Text("\(count) / \(all.count)").foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .accessibilityHint(count < all.count ? tr("Hepsini açar") : tr("Hepsini kapatır"))
        }
    }

    private func set(_ leagues: [String], _ isOn: Bool) {
        sports.setLeagues(isOn ? sports.leagues + leagues : sports.leagues.filter { !leagues.contains($0) })
    }

    private func row(_ title: String, isChosen: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(.tint)
            Text(title)
            Spacer()
        }
        .contentShape(.rect)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Maça elle kanal ekleme. Arama boşken spor kanalları görünür.
private struct MatchChannelPicker: View {
    let match: SportsMatch
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sports = SportsModel.shared
    @State private var query = ""

    private var channels: [MediaItem] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let catalog = model.catalog(of: .live) else { return Array(model.sportChannels().prefix(200)) }
        return Array(catalog.oncePerTitle(catalog.search(text)).prefix(200))
    }

    var body: some View {
        NavigationStack {
            List(channels) { channel in
                let isAdded = sports.ownChannels[match.id]?.contains { $0.id == channel.id } ?? false
                Button { sports.toggle(channel, for: match) } label: {
                    HStack(spacing: 12) {
                        Artwork(item: channel).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(channel.name)
                            SourceLabel(item: channel)
                        }
                        Spacer(minLength: 0)
                        if isAdded { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isAdded ? .isSelected : [])
            }
            .overlay {
                if channels.isEmpty {
                    if model.isLoading(.live) { ProgressView() } else { ContentUnavailableView(tr("Kanal bulunamadı"), systemImage: "tv") }
                }
            }
            .topSearch(text: $query, prompt: tr("Kanal ara"))
            .navigationTitle(tr("Kanal ekle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { dismiss() } }
        }
        .task { await model.loadIfNeeded(.live) }
    }
}

extension SportsKind {
    var symbol: String {
        switch self {
        case .football: "soccerball"
        case .basketball: "basketball.fill"
        case .motor: "flag.checkered"
        case .tennis: "tennis.racket"
        }
    }
}
