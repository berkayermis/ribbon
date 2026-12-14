import AppKit
import Observation
import os

/// Uygulamanın paylaşılan durumu. Menü ve onboarding bunu okur.
@MainActor @Observable
final class AppState {
    private static let log = Logger(subsystem: "com.berkayermis.glossmark", category: "AppState")
    let permissions = Permissions()
    let kindle = KindleWindowTracker()
    let pipeline: PagePipeline
    let speech = SpeechService()
    let query: QueryCoordinator
    let bridge = CLIBridge()
    /// Son push-to-talk sorusu (M3'te QueryCoordinator'a gider).
    private(set) var lastQuestion: String?
    @ObservationIgnored private(set) var overlay: OverlayController!

    /// M1 doğrulaması için. Normal okumada kapalı.
    var showsDebugBoxes = false {
        didSet { overlay.showsDebugBoxes = showsDebugBoxes }
    }

    init() {
        pipeline = PagePipeline(tracker: kindle)
        query = QueryCoordinator(pipeline: pipeline, bridge: bridge)
        overlay = OverlayController(pipeline: pipeline, query: query)
    }

    var pageMenuTitle: String? {
        guard let page = pipeline.page else { return nil }
        var parts: [String] = []
        if let n = page.pageNumber { parts.append("Sayfa \(n)") }
        parts.append("\(page.words.count) kelime")
        if let d = pipeline.lastOCRDuration {
            let ms = Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
            parts.append("OCR \(Int(ms)) ms")
        }
        if page.containsSecrets { parts.append("gizli bilgi algılandı") }
        return parts.joined(separator: " · ")
    }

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
        overlay.start()
        pipeline.start()
    }

    // MARK: - Push-to-talk (M2)

    /// Kindle (veya Kindle sekmesi açık tarayıcı) öndeyse `true`. Push-to-talk sadece o zaman çalışır.
    var isKindleFrontmost: Bool {
        guard case .found(let w) = kindle.status else { return false }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == w.bundleID
    }

    var canListen: Bool {
        permissions.states[.microphone]?.isGranted == true
            && permissions.states[.speechRecognition]?.isGranted == true
    }

    func pushToTalkDown() {
        permissions.refresh()
        lastQuestion = nil
        query.clear()
        guard canListen else {
            speech.reset()
            return
        }
        // Soru anındaki sayfa güncel olsun.
        pipeline.requestFreshCapture()
        let context = pipeline.page.map(ContextualStrings.from(page:)) ?? []
        speech.start(contextualStrings: context)
    }

    func pushToTalkUp() async {
        guard speech.isActive else { return }
        let text = await speech.stop()
        lastQuestion = text.isEmpty ? nil : text
        if let q = lastQuestion { query.ask(q) }
        // Transkript loglanmaz; sadece uzunluğu.
        Self.log.info("question captured: \(text.count) chars")
    }

    func checkClaude() async {
        guard !isCheckingClaude else { return }
        isCheckingClaude = true
        defer { isCheckingClaude = false }
        let health = await ClaudeCLI.checkHealth()
        claudeHealth = health
        if health.isOK { Task { [bridge] in await bridge.prewarm() } }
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
