import AppKit

/// Kindle penceresinin üstüne oturan, tıklamaları geçiren şeffaf panel ve çizim katmanları.
/// M1: debug katmanı (her kelimeye kutu). M3: alt çizgiler.
@MainActor
final class OverlayController {
    var showsDebugBoxes = false {
        didSet { refresh() }
    }

    private let pipeline: PagePipeline
    private let query: QueryCoordinator
    private let panel = OverlayPanel()
    private let boxesView = DebugBoxesView()
    private let underlineView = HighlightView()
    private let card = CardController()
    private var lastPageHash: String?
    private var shownCard: CardContent?
    private var shownWindowFrame: NSRect?
    private var shownAnchor: NSRect?
    private var activationObserver: NSObjectProtocol?

    init(pipeline: PagePipeline, query: QueryCoordinator) {
        self.pipeline = pipeline
        self.query = query
        let root = NSView()
        for v in [boxesView, underlineView] {
            v.frame = root.bounds
            v.autoresizingMask = [.width, .height]
            root.addSubview(v)
        }
        panel.contentView = root
    }

    func start() {
        pipeline.onUpdate = { [weak self] in
            guard let self else { return }
            let hash = self.pipeline.page?.hash
            if hash != self.lastPageHash {
                if self.lastPageHash != nil { self.query.resetClaudeContext() }
                self.lastPageHash = hash
            }
            self.query.pageDidChange(to: hash)
            self.refresh()
        }
        card.onClose = { [weak self] in
            self?.shownCard = nil
            self?.query.closeCard()
        }
        query.onChange = { [weak self] in self?.refresh() }
        pipeline.onVisualChange = { [weak self] in
            // Sayfa çevrilmiş olabilir: OCR'ı beklemeden işareti söndür. Aynı sayfaysa refresh geri getirir.
            self?.underlineView.update(rects: [])
        }
        // Kindle öne gelince / arkaya gidince hemen göster / gizle.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        if let page = pipeline.page { query.syncHighlight(to: page) }
        let highlightRects: [CGRect] = {
            guard let page = pipeline.page, let h = query.highlight, h.pageHash == page.hash,
                  h.layoutID == page.layoutID, h.isVisible else { return [] }
            return LocalMatcher.lineRects(for: h.match, in: page)
        }()
        pipeline.isAttentive = !highlightRects.isEmpty || query.card != nil
        guard let window = pipeline.window, let page = pipeline.page, Self.isReadable(window) else {
            panel.orderOut(nil)
            hideCard(reason: pipeline.window == nil ? "no window" : pipeline.page == nil ? "no page"
                     : "not frontmost: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil")")
            return
        }
        let mapper = CoordinateMapper.current(windowFrame: window.frame)
        updateCard(page: page, mapper: mapper, highlightRects: highlightRects)
        guard showsDebugBoxes || !highlightRects.isEmpty else {
            panel.orderOut(nil)
            return
        }
        let frame = mapper.appKitWindowFrame
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        boxesView.isHidden = !showsDebugBoxes
        if showsDebugBoxes { boxesView.update(page: page, mapper: mapper) }
        underlineView.update(rects: highlightRects.map(mapper.viewRect))
        panel.orderFrontRegardless()
    }

    private func updateCard(page: PageModel, mapper: CoordinateMapper, highlightRects: [CGRect]) {
        guard let content = query.card else {
            hideCard(reason: "query card nil")
            return
        }
        let windowFrame = mapper.appKitWindowFrame
        let anchorRect = highlightRects.first.map { mapper.appKitRect($0) }
        guard content != shownCard || windowFrame != shownWindowFrame || anchorRect != shownAnchor
                || !card.isVisible else { return }
        shownCard = content
        shownWindowFrame = windowFrame
        shownAnchor = anchorRect
        let textBlock = page.textBlockBox == .zero ? windowFrame.insetBy(dx: windowFrame.width * 0.15, dy: 40)
            : mapper.appKitRect(page.textBlockBox)
        card.show(content, windowFrame: windowFrame, textBlock: textBlock,
                  anchor: anchorRect)
    }

    private func hideCard(reason: String) {
        guard card.isVisible else { return }
        shownCard = nil
        let onClose = card.onClose
        card.onClose = nil        // programla kapatma: soru durumunu değiştirme
        card.close(reason: reason)
        card.onClose = onClose
    }

    /// Overlay sadece Kindle (veya Kindle sekmesi açık tarayıcı) öndeyken görünür.
    /// Kart ve vurgu ne zaman görünür?
    /// - Kindle (veya Glossmark'ın kendi paneli) öndeyse: evet.
    /// - Başka bir uygulama odağı aldıysa ama Kindle penceresini örtmüyorsa: evet. Örneğin bir uygulama
    ///   pencere açmadan odağı alır; Kindle ekranda aynen durur, kart kaybolmamalı.
    /// - Başka bir pencere Kindle'ı örtüyorsa: hayır.
    private static func isReadable(_ window: KindleWindowTracker.KindleWindow) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if front == window.bundleID || front == Bundle.main.bundleIdentifier { return true }
        return !isCovered(window)
    }

    /// Kindle penceresinin üstündeki normal pencerelerin çerçevelerine bakar.
    /// Güvenlik: sadece katman, sahip PID ve çerçeve okunur; başlık ve içerik okunmaz.
    private static func isCovered(_ window: KindleWindowTracker.KindleWindow) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow, .excludeDesktopElements],
                                                    window.windowID) as? [[String: Any]] else { return true }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frames: [CGRect] = list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                  let b = info[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return r
        }
        return coveredFraction(of: window.frame, by: frames) > 0.25
    }

    /// Pencerenin, üstteki çerçevelerle örtülen yaklaşık oranı (örnekleme ile, 0...1).
    nonisolated static func coveredFraction(of target: CGRect, by frames: [CGRect]) -> Double {
        guard target.width > 0, target.height > 0, !frames.isEmpty else { return 0 }
        let n = 24
        var hit = 0
        for i in 0..<n {
            for j in 0..<n {
                let p = CGPoint(x: target.minX + (Double(i) + 0.5) / Double(n) * target.width,
                                y: target.minY + (Double(j) + 0.5) / Double(n) * target.height)
                if frames.contains(where: { $0.contains(p) }) { hit += 1 }
            }
        }
        return Double(hit) / Double(n * n)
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

/// Soru cevabı için fosforlu kalem vurgusu (2026-12-14 kullanıcı seçimi).
/// Yarı saydam, yumuşak köşeli; yumuşakça belirir ve söner. Çok satırlı ifadede her satıra ayrı.
final class HighlightView: NSView {
    static let color = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.2, alpha: 1)
    static let opacity: Float = 0.34
    private var rects: [CGRect] = []
    private let shape = CAShapeLayer()

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = Self.color.cgColor
        shape.opacity = 0
        layer?.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        shape.frame = bounds
    }

    func update(rects: [CGRect]) {
        guard rects != self.rects else { return }
        let wasEmpty = self.rects.isEmpty
        self.rects = rects
        if !rects.isEmpty {
            let path = CGMutablePath()
            for r in rects {
                let marker = r.insetBy(dx: -2.5, dy: -1.5)
                path.addRoundedRect(in: marker, cornerWidth: 3.5, cornerHeight: 3.5)
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shape.path = path
            CATransaction.commit()
        }
        let target: Float = rects.isEmpty ? 0 : Self.opacity
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = shape.presentation()?.opacity ?? shape.opacity
        fade.toValue = target
        fade.duration = rects.isEmpty ? 0.12 : (wasEmpty ? 0.22 : 0.15)
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        shape.opacity = target
        shape.add(fade, forKey: "fade")
    }
}
