import AppKit
import Observation
import ScreenCaptureKit
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "KindleWindowTracker")

/// Kindle for Mac penceresini ScreenCaptureKit ile bulur ve izler.
@MainActor @Observable
final class KindleWindowTracker {
    enum Status: Equatable {
        case unknown
        case noScreenPermission
        case notRunning
        case noWindow
        case found(KindleWindow)
        case error(String)
    }

    struct KindleWindow: Equatable {
        var windowID: CGWindowID
        var title: String?
        var bundleID: String
        /// Global ekran koordinatı, orijin sol üst (CG).
        var frame: CGRect
        var isOnScreen: Bool
    }

    private(set) var status: Status = .unknown
    @ObservationIgnored private var timer: Timer?

    var menuTitle: String {
        switch status {
        case .unknown: "Kindle aranıyor…"
        case .noScreenPermission: "Kindle bulunamadı (ekran kaydı izni yok)"
        case .notRunning: "Kindle bulunamadı (çalışmıyor)"
        case .noWindow: "Kindle bulunamadı (pencere yok)"
        case .found(let w): "Kindle bulundu — \(Int(w.frame.width))×\(Int(w.frame.height))"
        case .error(let e): "Kindle bulunamadı (\(e))"
        }
    }

    var isFound: Bool { if case .found = status { true } else { false } }

    func start(interval: TimeInterval = 2) {
        timer?.invalidate()
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() async {
        guard CGPreflightScreenCaptureAccess() else {
            status = .noScreenPermission
            return
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            status = Self.pick(from: content)
        } catch {
            log.error("SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            status = .error(error.localizedDescription)
        }
    }

    private static func pick(from content: SCShareableContent) -> Status {
        // Kaydedilmiş bundle id bile CaptureGuard'dan geçmek zorunda.
        func isKindle(_ app: SCRunningApplication?) -> Bool {
            guard let app else { return false }
            return CaptureGuard.isAllowedKindle(bundleID: app.bundleIdentifier,
                                                applicationName: app.applicationName)
        }

        guard let app = content.applications.first(where: isKindle) else { return .notRunning }

        if Settings.kindleBundleID != app.bundleIdentifier {
            log.notice("Kindle bundle id: \(app.bundleIdentifier, privacy: .public) (\(app.applicationName, privacy: .public))")
            Settings.kindleBundleID = app.bundleIdentifier
        }

        // Normal katmandaki, makul büyüklükteki en büyük pencere; ekrandakiler önce.
        let candidates = content.windows.filter {
            isKindle($0.owningApplication) && $0.windowLayer == 0
                && $0.frame.width >= 200 && $0.frame.height >= 200
        }
        guard let best = candidates.max(by: { a, b in
            if a.isOnScreen != b.isOnScreen { return !a.isOnScreen }
            return a.frame.width * a.frame.height < b.frame.width * b.frame.height
        }) else { return .noWindow }

        return .found(KindleWindow(
            windowID: best.windowID, title: best.title, bundleID: app.bundleIdentifier,
            frame: best.frame, isOnScreen: best.isOnScreen))
    }
}
