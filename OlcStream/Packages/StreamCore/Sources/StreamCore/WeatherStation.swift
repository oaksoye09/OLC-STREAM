import Foundation

/// Havalimanlarındaki gerçek ölçümler. Türkiye'dekileri Meteoroloji Genel Müdürlüğü yapar, NOAA herkese açık yayınlar.
public struct WeatherStation: Equatable, Sendable {
    public let name: String
    /// Sorulan yere uzaklığı, kilometre.
    public let distance: Int
    let latitude: Double
    let longitude: Double
    let elevation: Double
    let temperature: Double
    let time: Date

    /// Tahminin ölçümden ne kadar saptığı.
    struct Correction: Equatable, Sendable {
        /// Sıcaklığa eklenecek derece.
        let degrees: Double
        /// En yakın istasyon.
        let station: WeatherStation
    }

    /// Bundan uzaktaki istasyon o yerin havasını anlatmaz.
    private static let reach = 80.0
    /// Ölçüm saatte bir ya da yarım saatte bir gelir.
    private static let oldest: TimeInterval = 90 * 60

    /// Yakındaki istasyonlarda ölçülen sıcaklıkla Open-Meteo'nun aynı yer ve an için söylediğinin farkı.
    /// Yalnızca fark taşındığı için istasyonun daha yüksekte ya da denize yakın olması sonucu bozmaz.
    static func correction(latitude: Double, longitude: Double, http: any HTTPFetching, now: Date = .now) async -> Correction? {
        // Bir boylam derecesi kutuplara doğru kısalır.
        let height = reach / 111
        let width = height / max(0.2, cos(latitude * .pi / 180))
        let box = [latitude - height, longitude - width, latitude + height, longitude + width]
            .map { String(($0 * 100).rounded() / 100) }.joined(separator: ",")
        var parts = URLComponents(string: "https://aviationweather.gov/api/data/metar")!
        parts.queryItems = [URLQueryItem(name: "bbox", value: box), URLQueryItem(name: "format", value: "json")]
        // Servis uygulamanın kendini tanıtmasını ister.
        let request = HTTPRequest(url: parts.url!, headers: ["User-Agent": "OlcStream"])
        guard let data = try? await http.data(for: request) else { return nil }
        let stations = nearest(in: data, latitude: latitude, longitude: longitude, now: now)
        guard !stations.isEmpty, let forecast = try? await http.data(for: Self.forecast(at: stations)) else { return nil }
        return correction(stations, forecast: forecast)
    }

    /// Ölçüm geç gelirse hava onu beklemez.
    static func quickCorrection(latitude: Double, longitude: Double, http: any HTTPFetching) async -> Correction? {
        await withTaskGroup(of: Correction?.self) { group in
            group.addTask { await correction(latitude: latitude, longitude: longitude, http: http) }
            group.addTask {
                try? await Task.sleep(for: .seconds(6))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    static func nearest(in data: Data, latitude: Double, longitude: Double, now: Date) -> [WeatherStation] {
        guard let answers = try? JSONDecoder().decode(LossyList<Metar>.self, from: data).elements else { return [] }
        return answers.compactMap { answer -> WeatherStation? in
            let time = Date(timeIntervalSince1970: answer.obsTime)
            let north = (answer.lat - latitude) * 111
            let east = (answer.lon - longitude) * 111 * cos(latitude * .pi / 180)
            let distance = (north * north + east * east).squareRoot()
            guard distance < reach, abs(now.timeIntervalSince(time)) < oldest else { return nil }
            return WeatherStation(
                name: title(answer.name), distance: Int(distance.rounded()), latitude: answer.lat, longitude: answer.lon,
                elevation: answer.elev, temperature: answer.temp, time: time)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(3).map { $0 }
    }

    /// "Tarsus/Çukurova Intl, ME, TR" yerine "Tarsus/Çukurova Havalimanı".
    private static func title(_ name: String) -> String {
        let place = name.split(separator: ",").first.map(String.init) ?? name
        let words = place.split(separator: " ").filter { !["Arpt", "Intl", "Airport"].contains($0) }
        return (words.map(String.init) + [tr("Havalimanı")]).joined(separator: " ")
    }

    private static func forecast(at stations: [WeatherStation]) -> HTTPRequest {
        func list(_ value: (WeatherStation) -> Double) -> String { stations.map { String(value($0)) }.joined(separator: ",") }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: list(\.latitude)), URLQueryItem(name: "longitude", value: list(\.longitude)),
            URLQueryItem(name: "elevation", value: list(\.elevation)), URLQueryItem(name: "hourly", value: "temperature_2m"),
            URLQueryItem(name: "past_hours", value: "3"), URLQueryItem(name: "forecast_hours", value: "2"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return HTTPRequest(url: parts.url!)
    }

    static func correction(_ stations: [WeatherStation], forecast data: Data) -> Correction? {
        // Tek yer sorulunca liste gelmez.
        let decoder = JSONDecoder()
        guard let forecasts = (try? decoder.decode([Forecast].self, from: data)) ?? (try? [decoder.decode(Forecast.self, from: data)]),
            forecasts.count == stations.count
        else { return nil }
        let errors = zip(stations, forecasts).compactMap { station, forecast -> (station: WeatherStation, error: Double, weight: Double)? in
            guard let expected = forecast.hourly.temperature(at: station.time.timeIntervalSince1970) else { return nil }
            let error = station.temperature - expected
            // On dereceden büyük fark tahminin değil ölçümün hatasıdır.
            guard abs(error) <= 10 else { return nil }
            return (station, error, 1 - Double(station.distance) / reach)
        }
        let total = errors.reduce(0) { $0 + $1.weight }
        guard let nearest = errors.first, total > 0 else { return nil }
        let mean = errors.reduce(0) { $0 + $1.error * $1.weight } / total
        return Correction(degrees: mean * nearest.weight, station: nearest.station)
    }

    private struct Metar: Decodable {
        let name: String
        let obsTime, temp, lat, lon, elev: Double
    }

    private struct Forecast: Decodable {
        struct Hours: Decodable {
            let time: [Double]
            let temperature_2m: [Double?]

            /// Ölçüm saat başında yapılmaz, iki saatin arası hesaplanır.
            func temperature(at moment: Double) -> Double? {
                let known = zip(time, temperature_2m).compactMap { time, value in value.map { (time: time, value: $0) } }
                guard let before = known.last(where: { $0.time <= moment }), let after = known.first(where: { $0.time >= moment }) else {
                    return nil
                }
                guard after.time > before.time else { return before.value }
                return before.value + (after.value - before.value) * (moment - before.time) / (after.time - before.time)
            }
        }
        let hourly: Hours
    }
}
