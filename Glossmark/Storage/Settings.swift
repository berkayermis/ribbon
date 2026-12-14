import Foundation

/// Kalıcı kullanıcı ayarları. M7'de bir ayarlar ekranı bunları düzenleyecek.
enum Settings {
    private static var defaults: UserDefaults { .standard }

    private enum Key {
        static let claudePath = "claudePath"
        static let kindleBundleID = "kindleBundleID"
    }

    /// Kullanıcının elle verdiği `claude` yolu. Boşsa otomatik bulunur.
    static var claudePath: String? {
        get { nonEmpty(defaults.string(forKey: Key.claudePath)) }
        set { defaults.set(newValue, forKey: Key.claudePath) }
    }

    /// İlk bulunuşta kaydedilen Kindle bundle id'si. Koda sabit yazılmaz.
    static var kindleBundleID: String? {
        get { nonEmpty(defaults.string(forKey: Key.kindleBundleID)) }
        set { defaults.set(newValue, forKey: Key.kindleBundleID) }
    }

    /// `~/Library/Application Support/Glossmark`
    static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Glossmark", isDirectory: true)
    }

    /// `claude` sürecinin çalıştığı boş dizin. Kullanıcının proje CLAUDE.md'leri buraya ulaşmaz.
    static var claudeWorkingDirectory: URL {
        appSupportDirectory.appendingPathComponent("claude-cwd", isDirectory: true)
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }
}
