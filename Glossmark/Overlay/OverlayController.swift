import AppKit

/// Kindle penceresinin üstüne oturan, tıklamaları geçiren şeffaf panel ve çizim katmanları.
/// M1: debug katmanı (her kelimeye kutu). M3: alt çizgiler.
@MainActor
final class OverlayController {
    var showsDebugBoxes = false {
        didSet { refresh() }
    }

    private let pipeline: PagePipeline
    private let panel = OverlayPanel()
    private let boxesView = DebugBoxesView()
    private var activationObserver: NSObjectProtocol?

    init(pipeline: PagePipeline) {
        self.pipeline = pipeline
        panel.contentView = boxesView
    }

    func start() {
        pipeline.onUpdate = { [weak self] in self?.refresh() }
        // Kindle öne gelince / arkaya gidince hemen göster / gizle.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        guard let window = pipeline.window, let page = pipeline.page,
              showsDebugBoxes, Self.isFrontmost(window) else {
            panel.orderOut(nil)
            return
        }
        let mapper = CoordinateMapper.current(windowFrame: window.frame)
        let frame = mapper.appKitWindowFrame
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        boxesView.update(page: page, mapper: mapper)
        panel.orderFrontRegardless()
    }

    /// Overlay sadece Kindle (veya Kindle sekmesi açık tarayıcı) öndeyken görünür.
    private static func isFrontmost(_ window: KindleWindowTracker.KindleWindow) -> Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == window.bundleID
    }
}

/// Kenarlıksız, tıklama geçiren, tüm masaüstlerinde ve tam ekranda görünen panel.
final class OverlayPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        ignoresMouseEvents = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        // Overlay hiçbir ekran yakalamasına girmesin (Glossmark'ın kendi yakalaması dahil).
        sharingType = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Her kelimenin etrafına ince kutu çizer. Kırmızı: ana metin, mavi: başlık/alt bilgi.
final class DebugBoxesView: NSView {
    private var page: PageModel?
    private var mapper: CoordinateMapper?

    override var isFlipped: Bool { true }

    func update(page: PageModel, mapper: CoordinateMapper) {
        self.page = page
        self.mapper = mapper
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let page, let mapper, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setLineWidth(1)
        let body = NSColor.systemRed.withAlphaComponent(0.85).cgColor
        let other = NSColor.systemTeal.withAlphaComponent(0.85).cgColor
        for word in page.words {
            ctx.setStrokeColor(page.lines[word.lineIndex].role == .body ? body : other)
            ctx.stroke(mapper.viewRect(word.box).insetBy(dx: -0.5, dy: -0.5))
        }
    }
}
