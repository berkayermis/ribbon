import AppKit
import Observation
import os

/// Uygulamanın paylaşılan durumu. Menü ve onboarding bunu okur.
@MainActor @Observable
final class AppState {
    private static let log = Logger(subsystem: "com.berkayermis.ribbon", category: "AppState")
    let permissions = Permissions()
    let kindle = KindleWindowTracker()
    let pipeline: PagePipeline
    let speech = SpeechService()
    let query: QueryCoordinator
    let bridge = CLIBridge()
    /// Son push-to-talk sorusu (M3'te QueryCoordinator'a gider).
    private(set) var lastQuestion: String?
    /// Shift kısa süre bırakılıp yeniden basılırsa önceki parça korunur ("what is that" … "downfall").
    private(set) var questionPrefix = ""
    @ObservationIgnored private var lastReleaseAt: ContinuousClock.Instant?
    static let continuationWindow: Duration = .milliseconds(2500)

    /// Çentikte gösterilen canlı soru: korunan parça + şu an söylenen.
    var liveQuestion: String {
        [questionPrefix, speech.transcript].filter { !$0.isEmpty }.joined(separator: " ")
    }

    nonisolated static func joinQuestion(prefix: String, _ text: String) -> String {
        [prefix, text].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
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
        if let n = page.pageNumber { parts.append(L("Page \(n)")) }
        parts.append(L("\(page.words.count) words"))
        if let d = pipeline.lastOCRDuration {
            let ms = Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
            parts.append("OCR \(Int(ms)) ms")
        }
        if page.containsSecrets { parts.append(L("sensitive content detected")) }
        return parts.joined(separator: " · ")
    }

    private(set) var claudeHealth: ClaudeCLI.Health?
    private(set) var isCheckingClaude = false

    var claudeMenuTitle: String {
        if isCheckingClaude { return L("Checking claude…") }
        return claudeHealth?.summary ?? L("claude not checked yet")
    }

    var needsOnboarding: Bool {
        !permissions.allRequiredGranted || claudeHealth?.isOK != true
    }

    func start() {
        speech.onTranscript = { [weak self] text in
            guard let self else { return }
            self.query.preview(Self.joinQuestion(prefix: self.questionPrefix, text))
        }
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
        if let at = lastReleaseAt, ContinuousClock.now - at < Self.continuationWindow, let q = lastQuestion {
            questionPrefix = q
        } else {
            questionPrefix = ""
        }
        lastReleaseAt = nil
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
        let spoken = await speech.stop()
        let text = Self.joinQuestion(prefix: questionPrefix, spoken)
        questionPrefix = ""
        lastReleaseAt = ContinuousClock.now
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
