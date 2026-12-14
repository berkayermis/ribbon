import AppKit
import Observation
import ScreenCaptureKit
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "KindleWindowTracker")

/// Kindle penceresini bulur ve izler: önce Kindle for Mac, yoksa tarayıcıdaki Kindle web okuyucusu.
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

    enum Source: Equatable {
        case app
        /// Tarayıcıdaki Kindle web okuyucusu. `url` her yakalamadan önce ve sonra yeniden denetlenir (M1).
        case web(browserName: String, url: String)
    }

    struct KindleWindow: Equatable {
        var windowID: CGWindowID
        var title: String?
        var bundleID: String
        var source: Source
        /// Global ekran koordinatı, orijin sol üst (CG).
        var frame: CGRect
        var isOnScreen: Bool
    }

    private(set) var status: Status = .unknown
    /// Yakalama için gereken ScreenCaptureKit penceresi. Sadece `.found` iken dolu.
    @ObservationIgnored private(set) var scWindow: SCWindow?
    /// Kindle web için otomasyon izni verilmemiş tarayıcılar.
    private(set) var automationDeniedBrowsers: [String] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isRefreshing = false

    var menuTitle: String {
        switch status {
        case .unknown: "Kindle aranıyor…"
        case .noScreenPermission: "Kindle bulunamadı (ekran kaydı izni yok)"
        case .notRunning: "Kindle bulunamadı (çalışmıyor)"
        case .noWindow: "Kindle bulunamadı (pencere yok)"
        case .found(let w):
            switch w.source {
            case .app: "Kindle bulundu — \(Int(w.frame.width))×\(Int(w.frame.height))"
            case .web(let browser, _): "Kindle web bulundu (\(browser)) — \(Int(w.frame.width))×\(Int(w.frame.height))"
            }
        case .error(let e): "Kindle bulunamadı (\(e))"
        }
    }

    var automationHint: String? {
        guard !isFound, !automationDeniedBrowsers.isEmpty else { return nil }
        return "Kindle web için izin gerekli: \(automationDeniedBrowsers.joined(separator: ", "))"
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
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        guard CGPreflightScreenCaptureAccess() else {
            scWindow = nil
            status = .noScreenPermission
            return
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            log.error("SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            scWindow = nil
            status = .error(error.localizedDescription)
            return
        }

        // 1) Kindle for Mac
        let appStatus = Self.pickApp(from: content)
        if case .found(let w) = appStatus {
            automationDeniedBrowsers = []
            scWindow = content.windows.first { $0.windowID == w.windowID }
            status = appStatus
            return
        }
        scWindow = nil

        // 2) Tarayıcıda Kindle web
        let browsers = WebKindleLocator.runningSupportedBrowsers()
        guard !browsers.isEmpty else {
            automationDeniedBrowsers = []
            status = appStatus
            return
        }
        let result = await WebKindleLocator.lookup(in: browsers)
        automationDeniedBrowsers = result.errors.compactMap {
            if case .automationDenied(let name) = $0 { name } else { nil }
        }
        if let web = Self.pickWeb(from: content, matches: result.matches) {
            scWindow = content.windows.first { $0.windowID == web.windowID }
            status = .found(web)
        } else {
            status = appStatus
        }
    }

    /// Web penceresi hâlâ Kindle sekmesini mi gösteriyor? Yakalamadan **sonra** çağrılır.
    /// Arada sekme değiştiyse `false` döner ve görüntü atılır.
    func webWindowStillKindle(_ window: KindleWindow) async -> Bool {
        guard case .web = window.source, let browser = WebKindleLocator.browser(bundleID: window.bundleID)
        else { return true }
        let result = await WebKindleLocator.lookup(in: [browser])
        // Tam olarak bir Kindle penceresi bu çerçevede olmalı.
        let same = result.matches.filter {
            CaptureGuard.isAllowedWebKindle(bundleID: $0.browserBundleID, url: $0.url)
                && Self.framesMatch($0.bounds, window.frame)
        }
        guard same.count == 1 else { return false }
        // Yakalama sırasında aynı çerçeveye başka bir tarayıcı penceresi gelmiş olabilir.
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        else { return false }
        let sameFrame = content.windows.filter {
            $0.owningApplication?.bundleIdentifier == window.bundleID && Self.isNormalWindow($0)
                && Self.framesMatch($0.frame, window.frame)
        }
        return sameFrame.count == 1 && sameFrame.first?.windowID == window.windowID
    }

    // MARK: - Seçim

    private static func isNormalWindow(_ w: SCWindow) -> Bool {
        w.windowLayer == 0 && w.frame.width >= 200 && w.frame.height >= 200
    }

    /// Ekrandakiler önce, sonra en büyük alan.
    private static func best(_ windows: [SCWindow]) -> SCWindow? {
        windows.max { a, b in
            if a.isOnScreen != b.isOnScreen { return !a.isOnScreen }
            return a.frame.width * a.frame.height < b.frame.width * b.frame.height
        }
    }

    private static func pickApp(from content: SCShareableContent) -> Status {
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

        guard let w = best(content.windows.filter { isKindle($0.owningApplication) && isNormalWindow($0) })
        else { return .noWindow }

        return .found(KindleWindow(
            windowID: w.windowID, title: w.title, bundleID: app.bundleIdentifier, source: .app,
            frame: w.frame, isOnScreen: w.isOnScreen))
    }

    /// AppleScript'in verdiği pencere sınırlarını aynı tarayıcının SCWindow'larıyla eşleştirir.
    private static func pickWeb(from content: SCShareableContent, matches: [WebKindleLocator.Match]) -> KindleWindow? {
        var found: [(SCWindow, WebKindleLocator.Match)] = []
        for match in matches {
            guard CaptureGuard.isAllowedWebKindle(bundleID: match.browserBundleID, url: match.url) else { continue }
            let candidates = content.windows.filter {
                $0.owningApplication?.bundleIdentifier == match.browserBundleID
                    && isNormalWindow($0)
                    && framesMatch($0.frame, match.bounds)
            }
            // Kimlik çerçeveyle eşleşiyor. Aynı çerçevede birden fazla pencere varsa hangisinin
            // Kindle olduğu bilinemez: reddet (fail closed).
            guard candidates.count == 1, let w = candidates.first else { continue }
            found.append((w, match))
        }
        guard let (w, match) = found.max(by: { a, b in
            if a.0.isOnScreen != b.0.isOnScreen { return !a.0.isOnScreen }
            return a.0.frame.width * a.0.frame.height < b.0.frame.width * b.0.frame.height
        }) else { return nil }

        let name = WebKindleLocator.browser(bundleID: match.browserBundleID)?.name ?? match.browserBundleID
        return KindleWindow(
            windowID: w.windowID, title: nil, bundleID: match.browserBundleID,
            source: .web(browserName: name, url: match.url), frame: w.frame, isOnScreen: w.isOnScreen)
    }

    nonisolated static func framesMatch(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
