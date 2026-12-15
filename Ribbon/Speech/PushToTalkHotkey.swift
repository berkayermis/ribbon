import AppKit
import CoreGraphics

/// Bas-konuş tetikleyicisi: seçilen tuşu (`Settings.talkKey`, varsayılan Shift) tek başına basılı tut.
/// Tuş Ayarlar'dan değiştirilir (2026-12-15 kullanıcı kararı).
///
/// - Sadece seçilen tuşun durumu okunur (`CGEventSource`). Yazılan harfler okunmaz.
/// - Büyük harf yazarken basılan kısa Shift'ler tetiklemesin diye eşik süresi var.
/// - Sadece `isEnabled()` doğruyken (Kindle öndeyken) başlar.
@MainActor
final class PushToTalkHotkey {
    /// Tuş bu süre tek başına basılı kalınca dinleme başlar.
    static let holdThreshold: TimeInterval = 0.25
    static let pollInterval: TimeInterval = 0.03

    private let isEnabled: () -> Bool
    private let onDown: () -> Void
    private let onUp: () -> Void
    private var timer: Timer?
    private var shiftSince: Date?
    private var isDown = false
    /// Tuş başka bir değiştiriciyle birlikte basıldıysa bu basış boyunca tetikleme.
    private var spoiled = false

    init(isEnabled: @escaping () -> Bool, onDown: @escaping () -> Void, onUp: @escaping () -> Void) {
        self.isEnabled = isEnabled
        self.onDown = onDown
        self.onUp = onUp
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let key = Settings.talkKey
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let keyDown = key.kind == .key
            && CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(key.keyCode))
        let now = Date()

        switch key.evaluate(flags: flags, keyIsDown: keyDown) {
        case .alone:
            if shiftSince == nil {
                shiftSince = now
                spoiled = false
            }
            if !isDown, !spoiled, let since = shiftSince, now.timeIntervalSince(since) >= Self.holdThreshold {
                guard isEnabled() else { spoiled = true; return }
                isDown = true
                onDown()
            }
        case .withOthers:
            if shiftSince == nil { shiftSince = now }
            spoiled = true
        case .released:
            shiftSince = nil
            spoiled = false
            if isDown {
                isDown = false
                onUp()
            }
        }
    }
}
