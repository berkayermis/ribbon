import Foundation

/// Glossmark'ın hangi pencereyi görebileceğine karar veren tek yer.
///
/// Kural: varsayılan **reddet**. Sadece Amazon'un Kindle uygulaması izinli.
/// Şifre yöneticileri ve anahtar zinciri gibi uygulamalar her koşulda reddedilir,
/// adı "Kindle" içerse bile.
enum CaptureGuard {

    /// Her koşulda reddedilen uygulamalar (bundle id ön ekleri, küçük harf).
    static let deniedBundlePrefixes: [String] = [
        "com.apple.passwords",          // Passwords
        "com.apple.keychainaccess",     // Keychain Access
        "com.apple.systempreferences",  // System Settings
        "com.apple.systemsettings",
        "com.1password.",               // 1Password 8
        "com.agilebits.",               // 1Password 7 ve öncesi
        "com.bitwarden.",
        "com.dashlane.",
        "com.lastpass.",
        "org.keepassxc.",
        "com.keepassium.",
        "in.sinew.enpass",              // Enpass
        "me.proton.pass",
        "ch.protonmail.pass",
        "com.nordpass.",
        "com.roboform.",
        "com.keepersecurity.",
    ]

    /// Kindle olarak kabul edilmek için bundle id bu ön ekle başlamalı.
    /// Tam bundle id koda yazılmaz (sürüme göre değişebilir), sadece yayıncı ön eki.
    static let requiredBundlePrefix = "com.amazon."

    static func isDenied(bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return deniedBundlePrefixes.contains { id.hasPrefix($0) }
    }

    /// Bir uygulama yakalanabilir mi? Ad "Kindle" içermeli, bundle id Amazon'a ait olmalı
    /// ve reddedilenler listesinde olmamalı.
    static func isAllowedKindle(bundleID: String, applicationName: String) -> Bool {
        guard !isDenied(bundleID: bundleID) else { return false }
        guard bundleID.lowercased().hasPrefix(requiredBundlePrefix) else { return false }
        return applicationName.localizedCaseInsensitiveContains("Kindle")
    }

    /// Tarayıcı penceresi yakalanabilir mi? Tarayıcı destekli listede olmalı ve görünen sekmenin
    /// adresi Kindle web okuyucusu olmalı. Adres değişince bu kontrol hemen `false` döner.
    static func isAllowedWebKindle(bundleID: String, url: String) -> Bool {
        guard !isDenied(bundleID: bundleID) else { return false }
        guard WebKindleLocator.browser(bundleID: bundleID) != nil else { return false }
        return KindleURLPolicy.isKindleReader(url)
    }
}
