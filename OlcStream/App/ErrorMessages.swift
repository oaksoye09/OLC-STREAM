import StreamCore

extension Error {
    /// Ekranda gösterilecek açıklama. Sistem hataları adres (ve parola) içerebildiği için aynen gösterilmez.
    var userMessage: String {
        if self is StorageError {
            return tr("Hesap bilgileri telefonda saklanamadı veya okunamadı. Hesabı silip yeniden ekle.")
        }
        if self is PlexError {
            return tr("Bu Plex hesabında erişebildiğin bir sunucu yok.")
        }
        switch self as? AccountError {
        case .wrongLogin: return tr("Mail veya parola yanlış. Yeni kaydolduysan önce maildeki kodu yaz.")
        case .codeRejected: return tr("Kod yanlış veya süresi dolmuş. Yeni kod isteyebilirsin.")
        case .notAccepted: return tr("Kayıt kabul edilmedi. Bu mail zaten kayıtlı olabilir, giriş yapmayı dene.")
        case .tooMany: return tr("Çok sık denendi. Biraz bekleyip yeniden dene.")
        case .signedOut: return tr("Oturum kapanmış. Yeniden giriş yap.")
        case nil: break
        }
        switch self as? BackupError {
        case .notABackup: return tr("Bu dosya bir \(appName) yedeği değil.")
        case .wrongPassword: return tr("Yedek açılamadı. Parola yanlış veya dosya bozuk.")
        case nil: break
        }
        switch self as? PCloudError {
        case .denied: return tr("pCloud'da izin verilmedi.")
        case .signedOut: return tr("pCloud bağlantısı sona ermiş. Yeniden bağlan.")
        case .full: return tr("pCloud'da yer kalmamış.")
        case .refused(let code): return tr("Sunucu isteği reddetti (kod \(code)).")
        case nil: break
        }
        switch self as? AddonError {
        case .notAnAddon: return tr("Bu adreste çalışan bir eklenti bulunamadı. Adres genelde manifest.json ile biter.")
        case .needsConfiguration:
            return tr("Bu eklenti önce ayar istiyor. Eklentinin kendi sayfasında ayarlarını yap, sonra verdiği adresi buraya yapıştır.")
        case .noCatalog:
            return tr("Bu eklentide film, dizi veya kanal listesi yok, eklense de ekranda bir şey görünmez.")
        case .notInAccounts:
            return tr("Bu eklenti yalnızca liste veriyor ve bu içerik eklediğin hesaplarda bulunamadı.")
        case .noStream: return tr("Eklenti bu içerik için yayın vermedi, eklediğin hesaplarda da bulunamadı.")
        case .torrentOnly: return tr("Eklenti bu içerik için yalnızca torrent veriyor. \(appName) torrent açmaz.")
        case .onlyOnPage: return tr("Bu içerik yalnızca kendi sayfasında izlenebiliyor.")
        case nil: break
        }
        switch self as? SourceError {
        case .invalidAddress:
            return tr("Sunucu adresi geçersiz. Örnek: http://sunucu.com:8080")
        case .missingCredentials:
            return tr("Kullanıcı adı ve parola gerekli.")
        case .invalidCredentials:
            return tr("Kullanıcı adı veya parola yanlış. Stalker kullanıyorsan MAC adresin portalda tanımlı olmayabilir.")
        case .invalidMAC:
            return tr("MAC adresi geçersiz. Örnek: 00:1A:79:12:34:56")
        case .accountInactive(let status):
            return switch status.lowercased() {
            case "expired": tr("Hesabın süresi dolmuş.")
            case "banned", "disabled": tr("Hesap sağlayıcı tarafından kapatılmış.")
            default: tr("Hesap etkin değil (\(status)).")
            }
        case .unreachable:
            return tr("Sunucuya ulaşılamadı. Adresi ve internet bağlantını kontrol et.")
        case .secureConnectionFailed:
            return tr("Sunucuyla güvenli bağlantı kurulamadı.")
        case .httpStatus(let code):
            return tr("Sunucu isteği reddetti (kod \(code)).")
        case .unexpectedResponse:
            return tr("Sunucudan beklenmeyen bir yanıt geldi. Adres seçtiğin hesap türüne ait olmayabilir.")
        case .playbackRefused(let reason):
            return tr("Plex oynatmaya izin vermedi. Ev dışındaysan Plex Pass veya Remote Watch Pass gerekir. (\(reason))")
        case .notAPlaylist:
            return tr("Bu bir M3U kanal listesi değil.")
        case .cloudflare:
            return tr("Site Cloudflare doğrulaması gösterdi, içerik okunamadı. Biraz sonra yeniden dene.")
        case .siteUnavailable(let status):
            return tr("Site şu an yanıt vermiyor (kod \(status)). Biraz sonra yeniden dene.")
        case nil:
            return tr("Beklenmeyen bir sorun oluştu. Yeniden dene.")
        }
    }
}
