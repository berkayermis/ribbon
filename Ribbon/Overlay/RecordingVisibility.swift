import AppKit

extension NSPanel {
    /// Paneli ekran kayıtlarından gizler ya da gösterir (Ayarlar → "Show in screen recordings").
    /// Ayar değişince panel hemen güncellenir.
    func followRecordingSetting() {
        apply()
        NotificationCenter.default.addObserver(forName: Settings.showInRecordingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
    }

    private func apply() {
        sharingType = Settings.showInRecordings ? .readOnly : .none
    }
}
