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
        calendar.locale = Locale(identifier: "tr_TR")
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
                    if today.isEmpty { Text("Bu gün yeni bölüm yok.").foregroundStyle(.secondary) }
                    ForEach(today) { airing in
                        NavigationLink(value: airing.series) {
                            VStack(alignment: .leading) {
                                Text(airing.series.name)
                                Text([airingMark(airing), airing.episode.name].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            phoneSection
            if model.followedSeries.isEmpty {
                Text("Yeni bölümler, favorilere eklediğin ve izlediğin dizilerden gelir.").foregroundStyle(.secondary)
            }
            if phone.isAllowed { agenda }
        }
        .navigationTitle("Takvim")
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
                Toggle("Yeni bölümleri iPhone takvimine ekle", isOn: $addsEpisodes)
                    .onChange(of: addsEpisodes) { writeEpisodes() }
            } else if phone.canAsk {
                Button("iPhone takvimine izin ver", systemImage: "calendar.badge.plus") {
                    Task {
                        await phone.ask()
                        loadPhone()
                    }
                }
            } else {
                Link("Takvim iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
            }
        } footer: {
            if writeFailed {
                Text("Takvime yazılamadı. Biraz sonra yeniden dene.")
            } else if phone.isAllowed {
                Text("Bölümler ayrı bir OLC STREAM takvimine yazılır ve bu sayfa açıldıkça yenilenir. Kapatınca o takvim silinir, öteki takvimlerine dokunulmaz.")
            } else {
                Text("İzin verirsen bütün takvimlerindeki kayıtlar da burada görünür. Kayıtların telefonundan çıkmaz.")
            }
        }
    }

    private func loadPhone() {
        guard let interval = Self.calendar.dateInterval(of: .month, for: month) else { return }
        // Ayın sonuna gelindiğinde liste boş kalmasın diye sonraki ay da okunur.
        let end = Self.calendar.date(byAdding: .month, value: 1, to: interval.end) ?? interval.end
        phone.load(DateInterval(start: interval.start, end: end), calendar: Self.calendar, key: Self.key)
    }

    private func writeEpisodes() {
        do {
            if !addsEpisodes {
                try phone.removeOwnCalendar()
            } else if let airings {
                let episodes = airings.values.joined().map { airing in
                    let parts = airing.episode.day.split(separator: "-").compactMap { Int($0) }
                    return PhoneCalendar.Episode(
                        title: "\(airing.series.name) \(airingMark(airing))",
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

    /// iPhone takvimindeki kayıtlar, seçilen günden başlayarak gün gün.
    @ViewBuilder private var agenda: some View {
        let first = selected.hasPrefix(Self.key(month).prefix(7)) ? selected : "\(Self.key(month).prefix(7))-01"
        let days = Set(phone.entries.keys.filter { $0 >= first }).union([first]).sorted()
        ForEach(days, id: \.self) { day in
            Section(Self.title(of: day)) {
                if phone.entries[day] == nil { Text("iPhone takviminde bu gün kayıt yok.").foregroundStyle(.secondary) }
                ForEach(phone.entries[day] ?? []) { entry in
                    HStack(spacing: 12) {
                        Circle().fill(entry.color).frame(width: 10, height: 10)
                        VStack(alignment: .leading) {
                            Text(entry.title)
                            Text([entry.time ?? "Bütün gün", entry.calendar].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private static func title(of day: String) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return day }
        // Tarih UTC gece yarısıdır, aynı saat diliminde yazılmazsa gün kayabilir.
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: Locale(identifier: "tr_TR"))
        style.timeZone = .gmt
        return date.formatted(style)
    }

    private var monthGrid: some View {
        VStack(spacing: 14) {
            HStack {
                Button("Önceki ay", systemImage: "chevron.left") { move(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "tr_TR")))).font(.headline)
                Spacer()
                Button("Sonraki ay", systemImage: "chevron.right") { move(1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            // Liste satırındaki LazyVGrid'in yüksekliği durmadan değişip uygulamayı kapatıyordu.
            Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                GridRow {
                    ForEach(["Pt", "Sa", "Ça", "Pe", "Cu", "Ct", "Pz"], id: \.self) {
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
            [hasEpisode ? "Yeni bölüm var" : nil, phone.entries[key].map { "\($0.count) takvim kaydı" }]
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
