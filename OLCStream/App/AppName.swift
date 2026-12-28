import Foundation

/// Kullanıcının gördüğü ad. Yalnızca proje ayarındaki `CFBundleDisplayName` değişir;
/// paket kimliği, anahtarlık ve klasör adları kayıtlı hesaplar silinmesin diye aynı kalır.
let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "OLC STREAM"
