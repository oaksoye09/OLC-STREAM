import Foundation
import Observation
import StreamCore

/// Listede görünen radyolarda o an çalan şarkılar. Radyo çalınmaz, yalnızca yayının başındaki ad okunur.
@MainActor
@Observable
final class StationSongs {
    static let shared = StationSongs()

    struct Entry {
        /// Ad göndermeyen radyolarda `nil`.
        let song: RadioSong?
        let picture: URL?
        let date: Date
    }

    private(set) var entries: [String: Entry] = [:]
    /// Aynı anda birkaç radyoya sorulur, hızla kaydırırken internet boğulmaz.
    @ObservationIgnored private var running = 0
    @ObservationIgnored private var pictures: [String: URL] = [:]

    /// Satır ekranda kaldığı sürece çalışır, satır gidince iptal edilir.
    func follow(_ station: RadioStation) async {
        // Kaydırırken geçilen satırlar sorulmaz.
        guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
        while !Task.isCancelled {
            let age = entries[station.id].map { Date.now.timeIntervalSince($0.date) } ?? .infinity
            if age >= 85 { await load(station) }
            // Ad göndermeyen radyoya yeniden sorulmaz.
            if let entry = entries[station.id], entry.song == nil { return }
            try? await Task.sleep(for: .seconds(90))
        }
    }

    private func load(_ station: RadioStation) async {
        while running >= 4 {
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        }
        running += 1
        defer { running -= 1 }
        let song = await IcyTitle.current(at: station.url)
            .flatMap { RadioSong(streamTitle: $0, isTurkish: station.country == "TR") }
        guard !Task.isCancelled else { return }
        entries[station.id] = Entry(song: song, picture: nil, date: .now)
        // Logosu olan radyoda şarkıcının resmi aranmaz, arama servisinin sınırı düşüktür.
        guard station.logo == nil, let song, !song.artist.isEmpty else { return }
        var picture = pictures[song.artist]
        if picture == nil {
            picture = await ArtistArtwork(http: URLSessionFetcher()).artwork(for: song.artist, title: song.title)
            pictures[song.artist] = picture
        }
        if let picture { entries[station.id] = Entry(song: song, picture: picture, date: .now) }
    }
}

extension RadioSong {
    /// "Şarkı · Şarkıcı"
    var line: String { [title, artist].filter { !$0.isEmpty }.joined(separator: " · ") }
}
