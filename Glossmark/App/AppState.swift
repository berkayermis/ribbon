import AppKit
import Observation
import os

/// Uygulamanın paylaşılan durumu. Menü ve onboarding bunu okur.
@MainActor @Observable
final class AppState {
    private static let log = Logger(subsystem: "com.berkayermis.glossmark", category: "AppState")
    let permissions = Permissions()
    let kindle = KindleWindowTracker()

    private(set) var claudeHealth: ClaudeCLI.Health?
    private(set) var isCheckingClaude = false

    var claudeMenuTitle: String {
        if isCheckingClaude { return "claude kontrol ediliyor…" }
        return claudeHealth?.summary ?? "claude kontrol edilmedi"
    }

    var needsOnboarding: Bool {
        !permissions.allRequiredGranted || claudeHealth?.isOK != true
    }

    func start() {
        permissions.refresh()
        kindle.start()
    }

    func checkClaude() async {
        guard !isCheckingClaude else { return }
        isCheckingClaude = true
        defer { isCheckingClaude = false }
        let health = await ClaudeCLI.checkHealth()
        claudeHealth = health
        Self.log.notice("claude health: \(health.summary, privacy: .public)")
    }

    /// Ekran kaydı izni verildikten sonra ScreenCaptureKit'in izni görmesi için uygulamayı yeniden aç.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; /usr/bin/open -n \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
