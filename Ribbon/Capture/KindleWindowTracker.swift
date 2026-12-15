import AppKit
import Observation
import ScreenCaptureKit
import os

private let log = Logger(subsystem: "com.berkayermis.ribbon", category: "KindleWindowTracker")

/// Kindle for Mac penceresini bulur ve izler. Başka hiçbir uygulama desteklenmez (SECURITY.md §1).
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
        var bundleID: String
        /// Global ekran koordinatı, orijin sol üst (CG).
        var frame: CGRect
        var isOnScreen: Bool
    }

    private(set) var status: Status = .unknown
    /// Yakalama için gereken ScreenCaptureKit penceresi. Sadece `.found` iken dolu.
    @ObservationIgnored private(set) var scWindow: SCWindow?

    var menuTitle: String {
        switch status {
        case .unknown: L("Looking for Kindle…")
        case .noScreenPermission: L("Kindle not found (no screen recording permission)")
        case .notRunning: L("Kindle not found (Kindle for Mac is not running)")
        case .noWindow: L("Kindle not found (no window)")
        case .found(let w): L("Kindle found — \(Int(w.frame.width))×\(Int(w.frame.height))")
        case .error(let e): L("Kindle not found (\(e))")
        }
    }

    var isFound: Bool { if case .found = status { true } else { false } }

    func refresh() async {
        guard CGPreflightScreenCaptureAccess() else {
            scWindow = nil
            status = .noScreenPermission
            return
        }
        do {
            // Not: Bu API tüm pencerelerin listesini döndürür. Liste hemen uygulamaya göre süzülür;
            // Kindle dışındaki pencerelerin başlığı veya içeriği hiç okunmaz, saklanmaz.
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let (newStatus, window) = Self.pick(from: content)
            scWindow = window
            status = newStatus
        } catch {
            log.error("SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            scWindow = nil
            status = .error(error.localizedDescription)
        }
    }

    private static func isNormalWindow(_ w: SCWindow) -> Bool {
        w.windowLayer == 0 && w.frame.width >= 200 && w.frame.height >= 200
    }

    private static func pick(from content: SCShareableContent) -> (Status, SCWindow?) {
        func isKindle(_ app: SCRunningApplication?) -> Bool {
            guard let app else { return false }
            return CaptureGuard.isAllowedKindle(bundleID: app.bundleIdentifier, applicationName: app.applicationName)
        }

        guard let app = content.applications.first(where: isKindle) else { return (.notRunning, nil) }

        if Settings.kindleBundleID != app.bundleIdentifier {
            log.notice("Kindle bundle id: \(app.bundleIdentifier, privacy: .public)")
            Settings.kindleBundleID = app.bundleIdentifier
        }

        // Ekrandakiler önce, sonra en büyük alan.
        let best = content.windows
            .filter { isKindle($0.owningApplication) && isNormalWindow($0) }
            .max { a, b in
                if a.isOnScreen != b.isOnScreen { return !a.isOnScreen }
                return a.frame.width * a.frame.height < b.frame.width * b.frame.height
            }
        guard let w = best else { return (.noWindow, nil) }

        return (.found(KindleWindow(windowID: w.windowID, bundleID: app.bundleIdentifier,
                                    frame: w.frame, isOnScreen: w.isOnScreen)), w)
    }
}
