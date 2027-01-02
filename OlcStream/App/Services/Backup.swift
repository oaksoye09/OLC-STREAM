import CommonCrypto
import CryptoKit
import Foundation
import StreamCore

/// Hesaplar, favoriler ve izleme geçmişi. Hesap parolalarını da içerdiği için yalnızca şifreli yazılır.
struct Backup: Codable {
    struct Entry: Codable {
        let source: Source
        let secret: SourceSecret?
        /// Dosyadan eklenen listenin kendisi.
        let playlist: Data?
    }

    let entries: [Entry]
    let favorites: [MediaItem]
    let recents: [MediaItem]
    /// Eski yedeklerde yoktur.
    let recentDates: [String: Date]?
    /// Eski yedeklerde yoktur.
    let orders: [String: [String]]?
    let progress: WatchProgress?
    /// Ayarların özellik listesi.
    let settings: Data?
    /// İlk profilin dışındakiler. Eski yedeklerde yoktur.
    var profiles: [ProfileBackup]? = nil
}

/// Yedeğe giren ayarlar. Liste sıraları ayrıca saklanır.
@MainActor
enum BackupSettings {
    private static let keys = [
        AppLanguage.key, Profiles.asksKey, Names.channelsKey, Names.categoriesKey, Names.wordsKey, Names.plainKey, Names.matchesKey, Names.listsKey, LiveSettings.opening, LiveSettings.startsChannel, LiveSettings.opensFast, LiveSettings.hidesFirstFrames,
        LiveSettings.format, LiveSettings.buffer, LiveSettings.controlSeconds, LiveSettings.decoder, LiveSettings.deinterlacing, LiveSettings.lastCategory, LiveSettings.refreshHours, AppModel.recentHoursKey, AppModel.filmHoursKey, AppModel.seriesHoursKey, CustomGuide.hoursKey, PlayerEngine.storageKey,
        VideoScreen.playsNext, WeatherModel.clockKey, WeatherModel.dateKey, WeatherModel.weatherKey, WeatherModel.providerKey, WeatherModel.placeKey, WeatherModel.placesKey, PageWeatherSpot.storageKey, PlayerWeatherSpot.storageKey,
        AppModel.tmdbKey, AppModel.hiddenKey, RadioPlayer.favoritesKey, RadioPlayer.everywhereKey, OpeningScene.enabledKey,
        HomeScreenAction.storageKey, Notifier.enabledKey, Notifier.genresKey, Notifier.wishesKey, Notifier.episodesKey, Notifier.filmsKey, Notifier.rainKey, Notifier.rainLeadKey, Notifier.warningsKey, Notifier.warningLeadKey, Notifier.matchesKey, Notifier.matchLeadKey, SportsModel.teamsKey, SportsModel.leaguesKey, WeatherModel.feelsKey, WeatherModel.hourExtraKey, WeatherModel.hidesWarningsKey, "platformlar",
        SecureDNS.storageKey, SecureDNS.customKey, AppColor.iconKey, FilmChannelOrder.storageKey, FilmChannelOrder.firstKey, IconTheme.storageKey, IconGroup.skippedKey, AppColor.alwaysDarkKey, AppColor.dailyKey, IconChange.storageKey, IconChange.hoursKey, AppColor.menuKey,
        SubtitleStyle.colorKey, SubtitleStyle.backgroundKey, SubtitleStyle.sizeKey, SubtitleStyle.weightKey, SubtitleStyle.fontKey, SubtitleStyle.edgeKey, SubtitleStyle.positionKey, SubtitleStyle.languageKey, SubtitleStyle.sizeStepKey, SubtitleStyle.heightStepKey, SpokenControls.storageKey, ChildTime.limitKey, AddSourceView.asksKey, SubtitleReader.storageKey,
        LiveSettings.floating, MainTab.storageKey, ColorMode.storageKey, TextStyle.storageKey, TextScale.storageKey, PosterSize.storageKey,
        EpisodeLayout.storageKey, HomeRow.storageKey, HomeRow.hiddenKey, HomeRow.openedKey, HomeRow.simpleKey, HomeRow.simpleFavoritesKey, ConnectionSpot.enabledKey, ConnectionSpot.storageKey, HomeRow.accountLimitKey, HomeRow.capsulesKey, HomeRow.detailLimitKey, HomeDesign.storageKey, Interface.storageKey, ScreenDesign.storageKey, Palette.storageKey, CategoryRules.hiddenKey, CategoryRules.childKey, LiveSettings.skip, LiveSettings.guideShift, LiveSettings.background, OnAirFilms.previewKey, TitlePreview.enabledKey, SongMix.enabledKey, PreviewSound.key, PreviewSound.radioKey, PreviewSound.cameraKey, RadioCardChoice.orderKey, CardOrder.key, CardDurations.key, FloatingTour.opensItselfKey,
        LandscapeStart.storageKey, AudioLanguage.storageKey, StreamIdentity.storageKey, NewContentNotice.enabledKey, PictureRatio.storageKey, PauseInfo.enabledKey, PlayerLevels.enabledKey, Notifier.followedKey,
        AudioLanguage.liveKey, LiveTracks.subtitleKey, LiveTracks.lastAudioKey, LiveTracks.lastSubtitleKey, StreamIdentity.accountsKey, LiveSettings.infoStyle, LiveSettings.guideColor, LiveSettings.mutedSubtitles, LiveSettings.skipButton, LiveSettings.nextButton, LiveSettings.buttonPlace, LiveSettings.recap, LiveSettings.genres, 
        TraktAccount.clientKey, TraktAccount.reportsKey, TraktAccount.readsKey, MatchCenterModel.keyName,
    ] + EnhancementPlan.keys + RadioCardChoice.listKeys + LockSection.allCases.map(\.key) + WeatherModel.keyedProviders.map { WeatherModel.keyName($0) }

    /// Ayar değil, kullanıcının kendi ekledikleri: ayarlar sıfırlanınca da kalır.
    private static let kept: Set<String> = Set([
        Names.channelsKey, Names.categoriesKey, Names.wordsKey, Names.matchesKey, Names.listsKey, AppModel.tmdbKey, AppModel.hiddenKey,
        RadioPlayer.favoritesKey, Notifier.wishesKey, Notifier.followedKey, SportsModel.teamsKey, WeatherModel.placeKey, WeatherModel.placesKey,
        "platformlar", SecureDNS.customKey, FilmChannelOrder.storageKey, FilmChannelOrder.firstKey, CategoryRules.hiddenKey, CategoryRules.childKey, ChildTime.limitKey,
        StreamIdentity.accountsKey, TraktAccount.clientKey, MatchCenterModel.keyName,
    ]).union(WeatherModel.keyedProviders.map { WeatherModel.keyName($0) })

    /// Ayarları uygulamanın ilk hâline döndürür.
    static func reset() {
        for key in keys where !kept.contains(key) { UserDefaults.standard.removeObject(forKey: key) }
        LanguageChoice.choose(.system)
    }

    static func read() throws -> Data {
        let values = UserDefaults.standard.dictionaryRepresentation().filter { keys.contains($0.key) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }

    static func apply(_ data: Data) {
        let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        for (key, value) in values ?? [:] where keys.contains(key) { UserDefaults.standard.set(value, forKey: key) }
        LanguageChoice.start()
    }
}

enum BackupError: Error {
    case notABackup
    case wrongPassword
}

/// Dosya düzeni: 5 bayt imza, 16 bayt tuz, ardından AES-256-GCM ile şifrelenmiş içerik.
enum BackupCipher {
    private static let signature = Data("OLCY1".utf8)
    private static let saltLength = 16

    @concurrent
    static func seal(_ backup: Backup, password: String) async throws -> Data {
        let salt = Data((0..<saltLength).map { _ in UInt8.random(in: .min ... .max) })
        let content = try JSONEncoder().encode(backup)
        let box = try AES.GCM.seal(content, using: key(password: password, salt: salt), authenticating: signature)
        guard let sealed = box.combined else { throw BackupError.notABackup }
        return signature + salt + sealed
    }

    @concurrent
    static func open(_ data: Data, password: String) async throws -> Backup {
        guard data.starts(with: signature), data.count > signature.count + saltLength else {
            throw BackupError.notABackup
        }
        let body = data.dropFirst(signature.count)
        let salt = Data(body.prefix(saltLength))
        let content: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(body.dropFirst(saltLength)))
            content = try AES.GCM.open(box, using: key(password: password, salt: salt), authenticating: signature)
        } catch {
            throw BackupError.wrongPassword
        }
        return try JSONDecoder().decode(Backup.self, from: content)
    }

    private static let accountSignature = Data("OLCH1".utf8)

    /// Üyelik hesabına giden içerik: sıkıştırılır, sonra telefondan çıkmayan anahtarla şifrelenir.
    @concurrent
    static func seal(_ backup: Backup, key: SymmetricKey) async throws -> Data {
        let content = try (JSONEncoder().encode(backup) as NSData).compressed(using: .zlib) as Data
        guard let sealed = try AES.GCM.seal(content, using: key, authenticating: accountSignature).combined else {
            throw BackupError.notABackup
        }
        return accountSignature + sealed
    }

    @concurrent
    static func open(_ data: Data, key: SymmetricKey) async throws -> Backup {
        guard data.starts(with: accountSignature) else { throw BackupError.notABackup }
        let content: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(data.dropFirst(accountSignature.count)))
            content = try AES.GCM.open(box, using: key, authenticating: accountSignature)
        } catch {
            throw BackupError.wrongPassword
        }
        return try JSONDecoder().decode(Backup.self, from: (content as NSData).decompressed(using: .zlib) as Data)
    }

    /// Paroladan anahtar üretir. Yüksek tekrar sayısı parola denemeyi yavaşlatır.
    static func key(password: String, salt: Data) throws -> SymmetricKey {
        let passwordBytes = Array(password.utf8)
        let saltBytes = Array(salt)
        var derived = [UInt8](repeating: 0, count: kCCKeySizeAES256)
        let status = passwordBytes.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                bytes.bindMemory(to: CChar.self).baseAddress, bytes.count,
                saltBytes, saltBytes.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                &derived, derived.count)
        }
        guard status == kCCSuccess else { throw BackupError.wrongPassword }
        return SymmetricKey(data: derived)
    }
}
