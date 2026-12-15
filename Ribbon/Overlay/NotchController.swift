import AppKit
import Observation
import SwiftUI

/// Çentik paneli durumu. Şekil boyutu bu duruma göre SwiftUI içinde yay animasyonuyla değişir.
@MainActor @Observable
final class NotchModel {
    enum VoiceMode: Equatable { case none, listening, result }
    var isExpanded = false
    var voiceMode: VoiceMode = .none
    /// Çentiğin gerçek boyutu (nokta).
    var notchSize = CGSize(width: 200, height: 32)

    static let earWidth: CGFloat = 26
    static let voiceEarWidth: CGFloat = 34
    static let voiceRowHeight: CGFloat = 30
    /// Fareyle açılan ayraç şeridin boyutu.
    static let ribbonSize = CGSize(width: 44, height: 104)
    /// Kapalıyken çentiğin altından görünen ayraç ucu. Ribbon'ın açık olduğunu sessizce söyler.
    static let ribbonPeek: CGFloat = 5

    /// Siyah şeklin şu anki boyutu.
    var shapeSize: CGSize {
        if voiceMode != .none {
            return CGSize(width: notchSize.width + 2 * Self.voiceEarWidth,
                          height: notchSize.height + Self.voiceRowHeight)
        }
        // Boştayken gerçek çentikle birebir aynı: kulak yok, simge yok.
        return notchSize
    }

    /// Panelin sabit boyutu: en büyük durum sığar.
    var panelSize: CGSize {
        CGSize(width: notchSize.width + 2 * Self.voiceEarWidth + 20,
               height: notchSize.height + max(Self.ribbonSize.height, Self.voiceRowHeight) + 10)
    }
}

/// Çentik paneli: MacBook ekranının çentiğine oturan siyah şekil. Ribbon'ın tek arayüzü.
///
/// Panel sabit boyutludur ve şeffaftır. Sadece siyah şeklin üstündeyken fareyi alır; geri kalan
/// alanda tıklamalar alttaki pencerelere geçer (`ignoresMouseEvents` fare konumuna göre açılıp kapanır).
@MainActor
final class NotchController {
    static let resultDuration: Duration = .milliseconds(1200)
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)

    let model = NotchModel()
    private let state: AppState
    private let showOnboarding: () -> Void
    private let showSettings: () -> Void
    private var panel: NotchPanel?
    private var collapseTask: Task<Void, Never>?
    private var voiceTask: Task<Void, Never>?
    private var monitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var menuActions: [MenuAction] = []

    init(state: AppState, showOnboarding: @escaping () -> Void, showSettings: @escaping () -> Void) {
        self.state = state
        self.showOnboarding = showOnboarding
        self.showSettings = showSettings
    }

    func start() {
        rebuild()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        // Fare hareketi izleme izin gerektirmez (sadece klavye olayları gerektirir).
        let handler: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { e in handler(e); return e }) {
            monitors.append(l)
        }
    }

    /// Çentikli ekran: MacBook'un yerleşik ekranı. Yoksa (kapak kapalı) panel gösterilmez.
    static func notchScreen() -> NSScreen? {
        NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil && $0.safeAreaInsets.top > 0 }
    }

    private func rebuild() {
        guard let screen = Self.notchScreen(),
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        model.notchSize = CGSize(width: screen.frame.width - left.width - right.width,
                                 height: screen.safeAreaInsets.top)

        if panel == nil {
            let root = NotchView(model: model, state: state,
                                 showMenu: { [weak self] in self?.showMenu() })
            let host = FirstMouseHostingView(rootView: root)
            host.sizingOptions = []
            let panel = NotchPanel()
            let container = NSView()
            host.frame = container.bounds
            host.autoresizingMask = [.width, .height]
            container.addSubview(host)
            panel.contentView = container
            self.panel = panel
        }
        let size = model.panelSize
        panel?.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                               width: size.width, height: size.height), display: true)
        panel?.ignoresMouseEvents = true
        panel?.orderFrontRegardless()
    }

    /// Siyah şeklin ekran (AppKit) koordinatındaki dikdörtgeni.
    private func shapeRect() -> NSRect? {
        guard let screen = Self.notchScreen() else { return nil }
        let s = model.shapeSize
        return NSRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height,
                      width: s.width, height: s.height)
    }

    /// Fareye duyarlı alan: siyah şekil ve açıksa altındaki ayraç.
    private func hitRect() -> NSRect? {
        guard var rect = shapeRect(), let screen = Self.notchScreen() else { return nil }
        if model.voiceMode == .none {
            let r = CGSize(width: NotchModel.ribbonSize.width,
                           height: model.isExpanded ? NotchModel.ribbonSize.height : NotchModel.ribbonPeek)
            rect = rect.union(NSRect(x: screen.frame.midX - r.width / 2,
                                     y: screen.frame.maxY - model.notchSize.height - r.height,
                                     width: r.width, height: r.height))
        }
        return rect
    }

    private func mouseMoved() {
        guard let panel, let rect = hitRect() else { return }
        let inside = rect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside

        guard model.voiceMode == .none else { return }
        if inside {
            collapseTask?.cancel()
            collapseTask = nil
            // Kart açıkken ayraç zaten kartla birlikte aşağı inmiş durumda; üstüne yeni ayraç açma.
            if !model.isExpanded, state.query.card == nil { setExpanded(true) }
        } else if model.isExpanded, collapseTask == nil {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled else { return }
                self.collapseTask = nil
                if let r = self.hitRect(), !r.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
            }
        }
    }

    private func setExpanded(_ expanded: Bool) {
        if expanded { state.permissions.refresh() }
        model.isExpanded = expanded
    }

    /// Ayraca tıklanınca: kurulum, kutular, çıkış.
    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menuActions = []
        func add(_ title: String, _ action: @escaping () -> Void) {
            let handler = MenuAction(action)
            menuActions.append(handler)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
            item.target = handler
            menu.addItem(item)
        }
        if let info = state.pageMenuTitle {
            let item = NSMenuItem(title: info, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        let claude = NSMenuItem(title: state.claudeMenuTitle, action: nil, keyEquivalent: "")
        claude.isEnabled = false
        menu.addItem(claude)
        menu.addItem(.separator())
        add(L("Settings…")) { [weak self] in self?.showSettings() }
        add(L("Setup…")) { [weak self] in self?.showOnboarding() }
        add(state.showsDebugBoxes ? L("Hide word boxes") : L("Show word boxes")) { [weak self] in
            self?.state.showsDebugBoxes.toggle()
        }
        menu.addItem(.separator())
        add(L("Quit Ribbon")) { NSApp.terminate(nil) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Push-to-talk göstergesi. Panel boyutu değişmez; sadece şekil yumuşakça büyür.
    func setVoiceMode(_ mode: NotchModel.VoiceMode) {
        voiceTask?.cancel()
        collapseTask?.cancel()
        collapseTask = nil
        withAnimation(Self.spring) {
            model.isExpanded = false
            model.voiceMode = mode
        }
        if mode == .result {
            voiceTask = Task { [weak self] in
                try? await Task.sleep(for: Self.resultDuration)
                guard !Task.isCancelled else { return }
                self?.setVoiceMode(.none)
            }
        }
    }
}

/// Menü çubuğunun üstünde duran, odak almayan kenarlıksız panel.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        followRecordingSetting()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Odaksız panelde ilk tıklamayı kabul eden hosting view.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// NSMenuItem için kapanış tabanlı hedef.
final class MenuAction: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}
