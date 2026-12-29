import StreamCore
import SwiftUI

/// Hava sayfasındaki rüzgâr pusulası, güneşin yolu ve ayın durumu.
struct WeatherCards: View {
    let details: WeatherDetails

    var body: some View {
        if let wind = details.wind {
            Section("Rüzgâr") { windRow(wind) }
        }
        if let day = details.days.first, let sunrise = day.sunrise, let sunset = day.sunset, sunrise < sunset {
            Section("Güneş") { sunRow(start: day.start, sunrise: sunrise, sunset: sunset) }
        }
        Section("Ay") { moonRow }
    }

    private func windRow(_ wind: Double) -> some View {
        HStack(spacing: 20) {
            VStack(spacing: 10) {
                LabeledContent("Hız", value: speed(wind))
                if let gust = details.gust { LabeledContent("Ani rüzgâr", value: speed(gust)) }
                if let name = details.windDirection { LabeledContent("Estiği yön", value: name) }
            }
            if let direction = details.direction { WindCompass(direction: direction) }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func sunRow(start: Date, sunrise: Date, sunset: Date) -> some View {
        VStack(spacing: 10) {
            TimelineView(.everyMinute) { context in
                SunPath(start: start, sunrise: sunrise, sunset: sunset, now: context.date).frame(height: 90)
            }
            HStack {
                Label(clock(sunrise), systemImage: "sunrise")
                Spacer()
                Text(length(sunset.timeIntervalSince(sunrise))).foregroundStyle(.secondary)
                Spacer()
                Label(clock(sunset), systemImage: "sunset")
            }
            .font(.subheadline.monospacedDigit())
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var moonRow: some View {
        let moon = MoonPhase(at: .now)
        let days = MoonPhase.daysToFull(from: .now)
        return HStack(spacing: 20) {
            VStack(spacing: 10) {
                LabeledContent("Durumu", value: moon.title)
                LabeledContent("Aydınlık bölümü", value: "%\(MoonPhase.light(at: .now))")
                LabeledContent("Dolunay", value: days == 0 ? "Bugün" : "\(days) gün sonra")
            }
            Image(systemName: moon.symbol)
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
                .frame(width: 96)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func speed(_ value: Double) -> String { "\(Int(value.rounded())) km/sa" }

    private func clock(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "tr_TR"), timeZone: details.timeZone)
        return date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60) sa \(minutes % 60) dk gündüz"
    }
}

/// Ok, rüzgârın gittiği yönü gösterir.
private struct WindCompass: View {
    /// Rüzgârın geldiği yön, derece.
    let direction: Double

    var body: some View {
        ZStack {
            Circle().strokeBorder(.quaternary, lineWidth: 6)
            ForEach(Array(["K", "D", "G", "B"].enumerated()), id: \.offset) { index, name in
                let turn = Angle(degrees: Double(index) * 90)
                Text(name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(-turn)
                    .offset(y: -34)
                    .rotationEffect(turn)
            }
            Image(systemName: "arrow.up")
                .font(.title2.weight(.semibold))
                .rotationEffect(.degrees(direction + 180))
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }
}

/// Güneşin gün boyunca ufka göre yolu ve şimdiki yeri.
private struct SunPath: View {
    let start: Date
    let sunrise: Date
    let sunset: Date
    let now: Date

    private static let day: Double = 24 * 60 * 60

    /// Güneşin yüksekliği, öğlen 1, gece yarısı -1.
    private func height(_ seconds: Double) -> Double {
        let noon = (sunrise.timeIntervalSince(start) + sunset.timeIntervalSince(start)) / 2
        return cos((seconds - noon) / Self.day * 2 * .pi)
    }

    var body: some View {
        Canvas { context, size in
            func point(_ seconds: Double) -> CGPoint {
                let y = 8 + (1 - height(seconds)) / 2 * (size.height - 16)
                return CGPoint(x: seconds / Self.day * size.width, y: y)
            }
            var path = Path()
            path.move(to: point(0))
            for step in 1...96 { path.addLine(to: point(Double(step) / 96 * Self.day)) }
            let horizon = point(sunrise.timeIntervalSince(start)).y
            var above = context
            above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
            above.stroke(path, with: .color(.orange), lineWidth: 3)
            var below = context
            below.clip(to: Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)))
            below.stroke(path, with: .color(.gray.opacity(0.5)), lineWidth: 3)
            let line = Path(CGRect(x: 0, y: horizon, width: size.width, height: 1))
            context.fill(line, with: .color(.gray.opacity(0.6)))

            let seconds = min(max(now.timeIntervalSince(start), 0), Self.day)
            let sun = point(seconds)
            let isUp = now >= sunrise && now <= sunset
            let dot = Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14))
            context.fill(dot, with: .color(isUp ? .orange : .gray))
        }
        .accessibilityHidden(true)
    }
}

/// Eklenen şehirler ve şimdiki havaları. Dokunulan şehir hava sayfasında açılır.
struct WeatherPlacesView: View {
    @Environment(WeatherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var known: [String: PlaceWeather] = [:]
    @State private var text = ""
    @State private var isSearching = false
    @State private var notFound = false

    var body: some View {
        List {
            Section {
                Button {
                    if model.place != nil { model.useCurrentLocation() }
                    dismiss()
                } label: { currentRow }
                ForEach(model.places) { place in
                    Button {
                        model.choose(place)
                        dismiss()
                    } label: { row(place) }
                }
                .onDelete { model.removePlaces(at: $0) }
                .onMove { model.movePlaces(from: $0, to: $1) }
            } footer: {
                Text("Seçtiğin şehir, uygulamadaki hava satırında ve hava bildirimlerinde de kullanılır. Silmek için sola kaydır.")
            }
            Section {
                HStack {
                    TextField("İl veya ilçe yaz", text: $text).autocorrectionDisabled().onSubmit(add)
                    if isSearching {
                        ProgressView()
                    } else {
                        Button("Ekle", action: add).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if notFound {
                    Text("Bu yer bulunamadı. İlle birlikte yazmayı dene, örneğin: Kadıköy, İstanbul.").font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Şehirler")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.places.count) { known = await model.placeWeather() }
    }

    private var currentRow: some View {
        HStack(spacing: 12) {
            Label("Mevcut konum", systemImage: "location.fill").foregroundStyle(Color.primary)
            Spacer()
            if model.place == nil {
                if let weather = model.weather { Text(weather.temperatureText).font(.title2).foregroundStyle(Color.primary) }
                check
            }
        }
        .frame(minHeight: 44)
    }

    private func row(_ place: WeatherModel.Place) -> some View {
        let now = known[place.id]
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.headline).foregroundStyle(Color.primary)
                if let now { Text(summary(now)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer()
            if let now {
                Image(systemName: now.weather.symbol).foregroundStyle(.secondary)
                Text(now.weather.temperatureText).font(.title2).foregroundStyle(Color.primary)
            }
            if model.place == place { check }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var check: some View {
        Image(systemName: "checkmark").accessibilityLabel("Seçili")
    }

    private func summary(_ now: PlaceWeather) -> String {
        let range = now.high.flatMap { high in now.low.map { "\(Int($0.rounded()))° / \(Int(high.rounded()))°" } }
        return [now.weather.summary, range].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func add() {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isSearching else { return }
        isSearching = true
        notFound = false
        Task {
            let isFound = await model.choosePlace(name)
            notFound = !isFound
            if isFound { text = "" }
            isSearching = false
        }
    }
}
