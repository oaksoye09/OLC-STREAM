import EventKit
import StreamCore
import SwiftUI
import WidgetKit

/// Favori ve izlenen dizilerin yeni bölümlerinin yayın günleri.
struct CalendarView: View {
    private struct Airing: Identifiable {
        var id: String { "\(series.id)-\(episode.season)-\(episode.number)" }
        let series: MediaItem
        let episode: EpisodeDate
    }

    @Environment(AppModel.self) private var model
    @State private var airings: [String: [Airing]]?
    @State private var month = Date.now
    @State private var selected = Self.key(.now)
    @State private var phone = PhoneCalendar()
    /// Bilgisi alınamayan dizi varsa takvimdeki eski kayıtlar silinmez.
    @State private var isComplete = false
    @State private var writeFailed = false
    @AppStorage(PhoneCalendar.addsEpisodesKey) private var addsEpisodes = false
    @Environment(\.scenePhase) private var scenePhase

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.locale
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    var body: some View {
        List {
            Section { monthGrid }
            Section(Self.title(of: selected)) {
                if let airings {
                    let today = airings[selected] ?? []
                    if today.isEmpty, phone.entries[selected] == nil {
                        Text(phone.isAllowed ? tr("Bu gün kayıt yok.") : tr("Bu gün yeni bölüm yok.")).foregroundStyle(.secondary)
                    }
                    ForEach(today) { airing in
                        NavigationLink(value: airing.series) {
                            VStack(alignment: .leading) {
                                Text(airing.series.shownName)
                                Text([airingMark(airing), airing.episode.name].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
                phoneEntries
            }
            phoneSection
            if model.followedSeries.isEmpty {
                Text(tr("Yeni bölümler, favorilere eklediğin ve izlediğin dizilerden gelir.")).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Takvim"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if airings == nil { await load() } }
        .onChange(of: month, initial: true) { loadPhone() }
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            phone.refreshStatus()
            loadPhone()
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
            loadPhone()
            WidgetCenter.shared.reloadTimelines(ofKind: "takvim")
        }
    }

    @ViewBuilder private var phoneSection: some View {
        Section {
            if phone.isAllowed {
                Toggle(tr("Yeni bölümleri iPhone takvimine ekle"), isOn: $addsEpisodes)
                    .onChange(of: addsEpisodes) { writeEpisodes() }
            } else if phone.canAsk {
                Button(tr("iPhone takvimine izin ver"), systemImage: "calendar.badge.plus") {
                    Task {
                        await phone.ask()
                        loadPhone()
                    }
                }
            } else {
                Link(tr("Takvim iznini aç"), destination: URL(string: UIApplication.openSettingsURLString)!)
            }
        } footer: {
            if writeFailed {
                Text(tr("Takvime yazılamadı. Biraz sonra yeniden dene."))
            } else if phone.isAllowed {
                Text(tr("Bölümler ayrı bir Olc Stream takvimine yazılır ve bu sayfa açıldıkça yenilenir. Kapatınca o takvim silinir, öteki takvimlerine dokunulmaz."))
            } else {
                Text(tr("İzin verirsen bütün takvimlerindeki kayıtlar da burada görünür. Kayıtların telefonundan çıkmaz."))
            }
        }
    }

    private func loadPhone() {
        guard let interval = Self.calendar.dateInterval(of: .month, for: month) else { return }
        phone.load(interval, calendar: Self.calendar, key: Self.key)
    }

    private func writeEpisodes() {
        do {
            if !addsEpisodes {
                try phone.removeOwnCalendar()
            } else if let airings {
                let episodes = airings.values.joined().map { airing in
                    let parts = airing.episode.day.split(separator: "-").compactMap { Int($0) }
                    return PhoneCalendar.Episode(
                        title: "\(airing.series.shownName) \(airingMark(airing))",
                        day: DateComponents(year: parts.first, month: parts.dropFirst().first, day: parts.dropFirst(2).first))
                }
                try phone.write(episodes, isComplete: isComplete, calendar: Self.calendar)
            }
            writeFailed = false
        } catch {
            writeFailed = true
        }
    }

    private func airingMark(_ airing: Airing) -> String {
        WatchProgress.EpisodeMark(season: airing.episode.season, number: airing.episode.number).text
    }

    /// Yalnızca seçilen günün iPhone takvimi kayıtları.
    private var phoneEntries: some View {
        ForEach(phone.entries[selected] ?? []) { entry in
            HStack(spacing: 12) {
                Circle().fill(entry.color).frame(width: 10, height: 10)
                VStack(alignment: .leading) {
                    Text(entry.title)
                    Text([entry.time ?? tr("Bütün gün"), entry.calendar].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private static func title(of day: String) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return day }
        // Tarih UTC gece yarısıdır, aynı saat diliminde yazılmazsa gün kayabilir.
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: AppLanguage.locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }

    private var monthGrid: some View {
        VStack(spacing: 14) {
            HStack {
                Button(tr("Önceki ay"), systemImage: "chevron.left") { move(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(AppLanguage.locale))).font(.headline)
                Spacer()
                Button(tr("Sonraki ay"), systemImage: "chevron.right") { move(1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            // Liste satırındaki LazyVGrid'in yüksekliği durmadan değişip uygulamayı kapatıyordu.
            Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                GridRow {
                    ForEach([tr("Pt"), tr("Sa"), tr("Ça"), tr("Pe"), tr("Cu"), tr("Ct"), tr("Pz")], id: \.self) {
                        Text($0).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                let days = days
                ForEach(0..<6, id: \.self) { week in
                    GridRow {
                        ForEach(0..<7, id: \.self) { weekday in
                            let index = week * 7 + weekday
                            if index < days.count, let date = days[index] {
                                day(date)
                            } else {
                                Color.clear.frame(height: 40)
                            }
                        }
                    }
                }
            }
        }
    }

    private func day(_ date: Date) -> some View {
        let key = Self.key(date)
        let hasEpisode = airings?[key] != nil
        return Button {
            selected = key
        } label: {
            VStack(spacing: 3) {
                Text(Self.calendar.component(.day, from: date), format: .number)
                    .fontWeight(Self.calendar.isDateInToday(date) ? .bold : .regular)
                HStack(spacing: 3) {
                    if hasEpisode { Circle().fill(.tint).frame(width: 6, height: 6) }
                    if let entry = phone.entries[key]?.first { Circle().fill(entry.color).frame(width: 6, height: 6) }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(selected == key ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            [hasEpisode ? tr("Yeni bölüm var") : nil, phone.entries[key].map { tr("\($0.count) takvim kaydı") }]
                .compactMap { $0 }.joined(separator: ", "))
    }

    /// Ayın günleri, başında haftanın boş günleriyle.
    private var days: [Date?] {
        let calendar = Self.calendar
        guard let interval = calendar.dateInterval(of: .month, for: month),
            let range = calendar.range(of: .day, in: .month, for: month)
        else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading)
            + range.map { calendar.date(byAdding: .day, value: $0 - 1, to: interval.start) }
    }

    private func move(_ months: Int) {
        month = Self.calendar.date(byAdding: .month, value: months, to: month) ?? month
        // Seçili gün hep ekrandaki aydadır: bu ayda bugün, öteki aylarda ayın ilk günü.
        let isThisMonth = Self.calendar.isDate(month, equalTo: .now, toGranularity: .month)
        selected = isThisMonth ? Self.key(.now) : "\(Self.key(month).prefix(7))-01"
    }

    private func load() async {
        var found: [String: [Airing]] = [:]
        var isComplete = true
        for series in model.followedSeries.prefix(40) {
            guard let info = await model.info(for: series),
                let episodes = try? await model.titles.guide.episodeDates(of: info.id)
            else {
                isComplete = false
                continue
            }
            for episode in episodes { found[episode.day, default: []].append(Airing(series: series, episode: episode)) }
        }
        guard !Task.isCancelled else { return }
        airings = found
        self.isComplete = isComplete
        if addsEpisodes { writeEpisodes() }
    }
}
