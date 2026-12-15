import Foundation

/// Kalıcı kullanıcı ayarları. M7'de bir ayarlar ekranı bunları düzenleyecek.
enum Settings {
    private static var defaults: UserDefaults { .standard }

    private enum Key {
        static let claudePath = "claudePath"
        static let kindleBundleID = "kindleBundleID"
        static let talkKey = "talkKey"
        static let showInRecordings = "showInRecordings"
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

    /// Bas-konuş tuşu. Her yoklamada okunur; bu yüzden bellekte tutulur.
    @MainActor static var talkKey: TalkKey {
        get {
            if let cachedTalkKey { return cachedTalkKey }
            let key = defaults.data(forKey: Key.talkKey).flatMap { try? JSONDecoder().decode(TalkKey.self, from: $0) } ?? .shift
            cachedTalkKey = key
            return key
        }
        set {
            cachedTalkKey = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.talkKey)
        }
    }
    @MainActor private static var cachedTalkKey: TalkKey?

    /// Ribbon panelleri (çentik, kart, vurgu) başka uygulamaların ekran kayıtlarında görünsün mü.
    /// Varsayılan: hayır. Ribbon'ın kendi Kindle yakalaması bundan etkilenmez; o yalnızca Kindle penceresini alır.
    static let showInRecordingsChanged = Notification.Name("RibbonShowInRecordingsChanged")
    static var showInRecordings: Bool {
        get { defaults.bool(forKey: Key.showInRecordings) }
        set {
            defaults.set(newValue, forKey: Key.showInRecordings)
            NotificationCenter.default.post(name: showInRecordingsChanged, object: nil)
        }
    }

    /// `~/Library/Application Support/Ribbon`
    static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Ribbon", isDirectory: true)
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
