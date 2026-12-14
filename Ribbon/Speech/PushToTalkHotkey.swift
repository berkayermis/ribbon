import AppKit
import CoreGraphics

/// Push-to-talk tetikleyicisi: **Shift'i tek başına basılı tut** (2026-12-14 kullanıcı kararı).
/// ⌥Space Kindle'da sayfa çeviriyordu, fn (globe) tuşu sistemde dolu.
///
/// - Sadece değiştirici tuş durumu okunur (`CGEventSource.flagsState`). Hangi harflere basıldığı
///   okunmaz; Erişilebilirlik veya Giriş İzleme izni gerekmez.
/// - Büyük harf yazarken basılan kısa Shift'ler tetiklemesin diye eşik süresi var.
/// - Sadece `isEnabled()` doğruyken (Kindle öndeyken) başlar.
@MainActor
final class PushToTalkHotkey {
    /// Shift bu süre tek başına basılı kalınca dinleme başlar.
    static let holdThreshold: TimeInterval = 0.25
    static let pollInterval: TimeInterval = 0.03

    private let isEnabled: () -> Bool
    private let onDown: () -> Void
    private let onUp: () -> Void
    private var timer: Timer?
    private var shiftSince: Date?
    private var isDown = false
    /// Shift başka bir değiştiriciyle birlikte basıldıysa bu basış boyunca tetikleme.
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
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let state = Self.evaluate(flags: flags)
        let now = Date()

        switch state {
        case .shiftAlone:
            if shiftSince == nil {
                shiftSince = now
                spoiled = false
            }
            if !isDown, !spoiled, let since = shiftSince, now.timeIntervalSince(since) >= Self.holdThreshold {
                guard isEnabled() else { spoiled = true; return }
                isDown = true
                onDown()
            }
        case .shiftWithOthers:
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

    enum FlagState: Equatable { case shiftAlone, shiftWithOthers, released }

    /// Birim testli saf karar fonksiyonu.
    nonisolated static func evaluate(flags: CGEventFlags) -> FlagState {
        guard flags.contains(.maskShift) else { return .released }
        let others: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskSecondaryFn]
        return flags.isDisjoint(with: others) ? .shiftAlone : .shiftWithOthers
    }
}
