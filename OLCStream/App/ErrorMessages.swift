import StreamCore

extension Error {
    /// Ekranda gösterilecek açıklama. Sistem hataları adres (ve parola) içerebildiği için aynen gösterilmez.
    var userMessage: String {
        if self is StorageError {
            return "Hesap bilgileri telefonda saklanamadı veya okunamadı. Hesabı silip yeniden ekle."
        }
        if self is PlexError {
            return "Bu Plex hesabında erişebildiğin bir sunucu yok."
        }
        switch self as? AccountError {
        case .wrongLogin: return "Mail veya parola yanlış. Yeni kaydolduysan önce maildeki kodu yaz."
        case .codeRejected: return "Kod yanlış veya süresi dolmuş. Yeni kod isteyebilirsin."
        case .notAccepted: return "Kayıt kabul edilmedi. Bu mail zaten kayıtlı olabilir, giriş yapmayı dene."
        case .tooMany: return "Çok sık denendi. Biraz bekleyip yeniden dene."
        case .signedOut: return "Oturum kapanmış. Yeniden giriş yap."
        case nil: break
        }
        switch self as? BackupError {
        case .notABackup: return "Bu dosya bir \(appName) yedeği değil."
        case .wrongPassword: return "Yedek açılamadı. Parola yanlış veya dosya bozuk."
        case nil: break
        }
        switch self as? AddonError {
        case .notAnAddon: return "Bu adreste çalışan bir eklenti bulunamadı. Adres genelde manifest.json ile biter."
        case .needsConfiguration:
            return "Bu eklenti önce ayar istiyor. Eklentinin kendi sayfasında ayarlarını yap, sonra verdiği adresi buraya yapıştır."
        case .noCatalog:
            return "Bu eklentide film, dizi veya kanal listesi yok, eklense de ekranda bir şey görünmez."
        case .notInAccounts:
            return "Bu eklenti yalnızca liste veriyor ve bu içerik eklediğin hesaplarda bulunamadı."
        case .noStream: return "Eklenti bu içerik için yayın vermedi, eklediğin hesaplarda da bulunamadı."
        case .torrentOnly: return "Eklenti bu içerik için yalnızca torrent veriyor. \(appName) torrent açmaz."
        case .onlyOnPage: return "Bu içerik yalnızca kendi sayfasında izlenebiliyor."
        case nil: break
        }
        switch self as? SourceError {
        case .invalidAddress:
            return "Sunucu adresi geçersiz. Örnek: http://sunucu.com:8080"
        case .missingCredentials:
            return "Kullanıcı adı ve parola gerekli."
        case .invalidCredentials:
            return "Kullanıcı adı veya parola yanlış. Stalker kullanıyorsan MAC adresin portalda tanımlı olmayabilir."
        case .invalidMAC:
            return "MAC adresi geçersiz. Örnek: 00:1A:79:12:34:56"
        case .accountInactive(let status):
            return switch status.lowercased() {
            case "expired": "Hesabın süresi dolmuş."
            case "banned", "disabled": "Hesap sağlayıcı tarafından kapatılmış."
            default: "Hesap etkin değil (\(status))."
            }
        case .unreachable:
            return "Sunucuya ulaşılamadı. Adresi ve internet bağlantını kontrol et."
        case .secureConnectionFailed:
            return "Sunucuyla güvenli bağlantı kurulamadı."
        case .httpStatus(let code):
            return "Sunucu isteği reddetti (kod \(code))."
        case .unexpectedResponse:
            return "Sunucudan beklenmeyen bir yanıt geldi. Adres seçtiğin hesap türüne ait olmayabilir."
        case .playbackRefused(let reason):
            return "Plex oynatmaya izin vermedi. Ev dışındaysan Plex Pass veya Remote Watch Pass gerekir. (\(reason))"
        case .notAPlaylist:
            return "Bu bir M3U kanal listesi değil."
        case .cloudflare:
            return "Site Cloudflare doğrulaması gösterdi, içerik okunamadı. Biraz sonra yeniden dene."
        case .siteUnavailable(let status):
            return "Site şu an yanıt vermiyor (kod \(status)). Biraz sonra yeniden dene."
        case nil:
            return "Beklenmeyen bir sorun oluştu. Yeniden dene."
        }
    }
}
