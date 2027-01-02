import Charts
import StreamCore
import SwiftUI
import UIKit

/// "İzleme istatistiklerim": bir ayın özeti. Bilgi telefondan çıkmaz.
struct WatchStatsView: View {
    @State private var counter = WatchCounter.shared
    @State private var isLastMonth = false
    @State private var asksReset = false
    @State private var selectedDay: Date?
    @State private var selectedHour: Int?

    /// Renk türe aittir, sıraya göre değişmez.
    private static let kinds: [(kind: MediaKind, name: String, color: Color)] = [
        (.live, tr("Canlı"), .chart(light: 0x257DE0, dark: 0x338CED)),
        (.movie, tr("Film"), .chart(light: 0xF47230, dark: 0xE76624)),
        (.series, tr("Dizi"), .chart(light: 0x00B894, dark: 0x00A888)),
    ]

    var body: some View {
        let now = Date.now
        let date = isLastMonth ? Calendar.current.date(byAdding: .month, value: -1, to: now) ?? now : now
        let month = counter.stats.month(of: date)
        ScrollView {
            VStack(spacing: 16) {
                Picker(tr("Ay seç"), selection: $isLastMonth) {
                    Text(tr("Bu ay")).tag(false)
                    Text(tr("Geçen ay")).tag(true)
                }
                .pickerStyle(.segmented)
                if month.total == 0 {
                    ContentUnavailableView(
                        tr("Henüz kayıt yok"), systemImage: "chart.bar",
                        description: Text(tr("Sen izledikçe burası dolar. Sayım bu sürümle başladı.")))
                } else {
                    totals(month)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile(tr("İzlenen gün"), "\(month.watchedDays)")
                        tile(tr("Günlük ortalama"), Self.text(month.average))
                        tile(tr("En uzun seri"), tr("\(month.longestStreak) gün"))
                        tile(tr("İzlenen yayın"), "\(month.titles.count)")
                    }
                    titles(month)
                    days(month)
                    hours(month)
                }
                Text(tr("Bu bilgiler yalnızca telefonunda durur.")).font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(tr("İzleme istatistiklerim"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(tr("Sıfırla"), systemImage: "trash") { asksReset = true }
        }
        .confirmationDialog(tr("Bütün istatistikler silinsin mi?"), isPresented: $asksReset, titleVisibility: .visible) {
            Button(tr("Sil"), role: .destructive) { counter.reset() }
        }
        .onChange(of: isLastMonth) { selectedDay = nil }
    }

    private func totals(_ month: WatchStats.Month) -> some View {
        box(tr("Toplam süre")) {
            HStack(spacing: 20) {
                Chart(Self.kinds, id: \.kind) { entry in
                    SectorMark(
                        angle: .value("Süre", month.kinds[entry.kind] ?? 0), innerRadius: .ratio(0.72), angularInset: 1.5
                    )
                    .cornerRadius(4)
                    .foregroundStyle(entry.color)
                }
                .frame(width: 140, height: 140)
                .overlay { Text(Self.text(month.total)).font(.headline).multilineTextAlignment(.center).padding(24) }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Self.kinds, id: \.kind) { entry in
                        HStack(spacing: 8) {
                            Circle().fill(entry.color).frame(width: 10, height: 10).accessibilityHidden(true)
                            Text(entry.name)
                            Spacer(minLength: 0)
                            Text(Self.text(month.kinds[entry.kind] ?? 0)).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func titles(_ month: WatchStats.Month) -> some View {
        box(tr("En çok izlediklerin")) {
            VStack(spacing: 10) {
                ForEach(Array(month.titles.prefix(5).enumerated()), id: \.element.id) { index, title in
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                        Text(title.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Self.text(title.seconds)).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func days(_ month: WatchStats.Month) -> some View {
        let selected = selectedDay.flatMap { date in
            month.days.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
        }
        let note = selected.map { "\($0.date.formatted(.dateTime.day().month(.wide))): \(Self.text($0.seconds))" }
        return box(tr("Gün gün"), note: note) {
            Chart(month.days) { day in
                BarMark(x: .value("Gün", day.date, unit: .day), y: .value("Dakika", day.seconds / 60), width: .ratio(0.7))
                    .cornerRadius(4)
                    .foregroundStyle(Self.kinds[0].color.opacity(selected == nil || selected?.id == day.id ? 1 : 0.4))
            }
            .chartXSelection(value: $selectedDay)
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { AxisValueLabel(format: .dateTime.day()) } }
            .chartYAxis { minutesAxis }
            .frame(height: 160)
        }
    }

    private func hours(_ month: WatchStats.Month) -> some View {
        let note = selectedHour.flatMap { hour in
            month.hours.indices.contains(hour) ? tr("Saat \(hour): \(Self.text(month.hours[hour]))") : nil
        }
        return box(tr("Saat saat"), note: note) {
            Chart(Array(month.hours.enumerated()), id: \.offset) { hour, seconds in
                BarMark(x: .value("Saat", hour), y: .value("Dakika", seconds / 60), width: .ratio(0.7))
                    .cornerRadius(4)
                    .foregroundStyle(Self.kinds[0].color.opacity(selectedHour == nil || selectedHour == hour ? 1 : 0.4))
            }
            .chartXScale(domain: -1...24)
            .chartXSelection(value: $selectedHour)
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) { AxisValueLabel() } }
            .chartYAxis { minutesAxis }
            .frame(height: 160)
        }
    }

    private var minutesAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 3)) { value in
            AxisGridLine().foregroundStyle(.quaternary)
            AxisValueLabel { if let minutes = value.as(Double.self) { Text(Self.text(minutes * 60)) } }
        }
    }

    private func tile(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private func box(_ title: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
    }

    /// "2 sa 5 dk"
    private static func text(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes >= 60 else { return tr("\(minutes) dk") }
        return minutes % 60 == 0 ? tr("\(minutes / 60) sa") : tr("\(minutes / 60) sa \(minutes % 60) dk")
    }
}

extension Color {
    static func chart(light: Int, dark: Int) -> Color {
        Color(
            uiColor: UIColor { traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(
                    red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
    }
}
