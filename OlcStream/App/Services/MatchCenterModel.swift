import Foundation
import StreamCore

/// Açık maçın canlı bilgisi. Günlük istek hakkı az olduğu için yalnızca sayfa açıkken, üç dakikada bir yenilenir.
@MainActor
@Observable
final class MatchCenterModel {
    static let keyName = "macMerkeziAnahtari"
    static let interval = 3 * 60

    /// Sayfaya yeniden girince aynı istekler tekrarlanmaz.
    private struct Saved {
        var id: Int
        var center: MatchCenter?
        var date = Date.distantPast
        var tables: [StandingsTable]?
        var lineups: [TeamLineup] = []
        var lineupDate = Date.distantPast
    }
    private static var saved: [String: Saved] = [:]

    let match: SportsMatch
    private(set) var center: MatchCenter?
    private(set) var tables: [StandingsTable]?
    private(set) var lineups: [TeamLineup] = []
    private(set) var isLoading = false
    private(set) var problem: String?

    init(match: SportsMatch) {
        self.match = match
        show()
    }

    private func show() {
        guard let saved = Self.saved[match.id] else { return }
        center = saved.center
        tables = saved.tables
        lineups = saved.lineups
    }

    private func client(_ key: String) -> MatchCenterClient { MatchCenterClient(key: key, http: URLSessionFetcher()) }

    /// Sayfa açık kaldığı sürece çalışır.
    func follow(key: String) async {
        guard !key.isEmpty else { return }
        while !Task.isCancelled {
            await refresh(key: key)
            guard center?.isOver == false, problem == nil else { return }
            try? await Task.sleep(for: .seconds(Self.interval))
        }
    }

    func refresh(key: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            if Self.saved[match.id] == nil {
                guard let id = try await client(key).find(match) else {
                    problem = tr("Bu maçın canlı bilgisi kaynakta bulunamadı.")
                    return
                }
                Self.saved[match.id] = Saved(id: id)
            }
            guard let saved = Self.saved[match.id] else { return }
            if saved.center == nil || (saved.center?.isOver == false && saved.date.timeIntervalSinceNow < -60) {
                let new = try await client(key).center(saved.id)
                Self.saved[match.id]?.center = new
                Self.saved[match.id]?.date = .now
            }
            problem = nil
            show()
        } catch {
            if !Task.isCancelled { problem = Self.message(for: error) }
        }
    }

    func loadTable(key: String) async {
        guard tables == nil, let center else { return }
        do {
            Self.saved[match.id]?.tables = try await client(key).standings(leagueID: center.leagueID, season: center.season)
            show()
        } catch SourceError.httpStatus(400), SourceError.httpStatus(404) {
            Self.saved[match.id]?.tables = []
            show()
        } catch {
            if !Task.isCancelled { problem = Self.message(for: error) }
        }
    }

    /// Açıklanmamış kadroya on dakikada birden sık bakılmaz.
    func loadLineups(key: String) async {
        guard let saved = Self.saved[match.id], saved.lineups.isEmpty, saved.lineupDate.timeIntervalSinceNow < -10 * 60 else { return }
        do {
            Self.saved[match.id]?.lineups = try await client(key).lineups(saved.id)
            Self.saved[match.id]?.lineupDate = .now
            show()
        } catch SourceError.httpStatus(400), SourceError.httpStatus(404) {
            Self.saved[match.id]?.lineupDate = .now
        } catch {
            if !Task.isCancelled { problem = Self.message(for: error) }
        }
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case SourceError.invalidCredentials, SourceError.httpStatus(403): tr("Highlightly anahtarı kabul edilmedi. Spor ayarlarından kontrol et.")
        case SourceError.httpStatus(429): tr("Highlightly'nin bugünkü istek hakkı doldu, yarın yenilenir.")
        default: error.userMessage
        }
    }
}
