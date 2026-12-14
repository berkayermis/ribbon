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
    static let expandedSize = CGSize(width: 460, height: 170)

    /// Siyah şeklin şu anki boyutu.
    var shapeSize: CGSize {
        if voiceMode != .none {
            return CGSize(width: notchSize.width + 2 * Self.voiceEarWidth,
                          height: notchSize.height + Self.voiceRowHeight)
        }
        if isExpanded {
            return CGSize(width: max(Self.expandedSize.width, notchSize.width + 2 * Self.earWidth),
                          height: notchSize.height + Self.expandedSize.height)
        }
        return CGSize(width: notchSize.width + 2 * Self.earWidth, height: notchSize.height)
    }

    /// Panelin sabit boyutu: en büyük durum sığar.
    var panelSize: CGSize {
        CGSize(width: max(Self.expandedSize.width, notchSize.width + 2 * Self.voiceEarWidth) + 20,
               height: notchSize.height + max(Self.expandedSize.height, Self.voiceRowHeight) + 10)
    }
}

/// Çentik paneli: MacBook ekranının çentiğine oturan siyah şekil. Glossmark'ın tek arayüzü.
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
    private var panel: NotchPanel?
    private var collapseTask: Task<Void, Never>?
    private var voiceTask: Task<Void, Never>?
    private var monitors: [Any] = []
    private var screenObserver: NSObjectProtocol?

    init(state: AppState, showOnboarding: @escaping () -> Void) {
        self.state = state
        self.showOnboarding = showOnboarding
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
                                 showOnboarding: { [weak self] in self?.showOnboarding() })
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

    private func mouseMoved() {
        guard let panel, let rect = shapeRect() else { return }
        let inside = rect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside

        guard model.voiceMode == .none else { return }
        if inside {
            collapseTask?.cancel()
            collapseTask = nil
            if !model.isExpanded { setExpanded(true) }
        } else if model.isExpanded, collapseTask == nil {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled else { return }
                self.collapseTask = nil
                if let r = self.shapeRect(), !r.contains(NSEvent.mouseLocation) { self.setExpanded(false) }
            }
        }
    }

    private func setExpanded(_ expanded: Bool) {
        if expanded { state.permissions.refresh() }
        withAnimation(Self.spring) { model.isExpanded = expanded }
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
        sharingType = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Odaksız panelde ilk tıklamayı kabul eden hosting view.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
