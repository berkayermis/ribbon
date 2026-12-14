import AppKit
import Observation
import SwiftUI

/// Çentik paneli: MacBook ekranının çentiğine oturan, fareyle üstüne gelince açılan siyah panel.
/// Glossmark'ın tek arayüzü budur. Dock ve menü çubuğu ikonu yoktur.
@MainActor @Observable
final class NotchModel {
    enum VoiceMode: Equatable { case none, listening, result }
    var isExpanded = false
    var voiceMode: VoiceMode = .none
    /// Çentiğin gerçek boyutu (nokta). Panel çizimi bunu kullanır.
    var notchSize = CGSize(width: 200, height: 32)
}

@MainActor
final class NotchController {
    /// Çentiğin iki yanında, durum göstergesi için açılan kulak genişliği.
    static let earWidth: CGFloat = 26
    static let expandedSize = CGSize(width: 460, height: 170)
    static let voiceSize = CGSize(width: 520, height: 64)
    /// Sonuç transkripti bu süre görünür kalır (M4'te yerini kart alır).
    static let resultDuration: Duration = .seconds(4)

    let model = NotchModel()
    private let state: AppState
    private let showOnboarding: () -> Void
    private var panel: NotchPanel?
    private var collapseTask: Task<Void, Never>?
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
            let panel = NotchPanel()
            let host = NotchHostingView(rootView: root)
            // SwiftUI pencere boyutuna karışmasın: boyutu sadece setExpanded animasyonu belirler.
            // (Aksi hâlde iki taraf aynı anda boyut değiştirir ve AppKit NSGenericException fırlatır.)
            host.sizingOptions = []
            host.onHoverChange = { [weak self] inside in self?.hoverChanged(inside) }
            let container = NSView()
            host.frame = container.bounds
            host.autoresizingMask = [.width, .height]
            container.addSubview(host)
            panel.contentView = container
            self.panel = panel
        }
        model.isExpanded = false
        panel?.setFrame(frame(expanded: false, on: screen), display: true)
        panel?.orderFrontRegardless()
    }

    private func frame(expanded: Bool, on screen: NSScreen) -> NSRect {
        let size = model.voiceMode != .none
            ? CGSize(width: max(Self.voiceSize.width, model.notchSize.width + 2 * Self.earWidth),
                     height: model.notchSize.height + Self.voiceSize.height)
            : expanded
            ? CGSize(width: max(Self.expandedSize.width, model.notchSize.width + 2 * Self.earWidth),
                     height: model.notchSize.height + Self.expandedSize.height)
            : CGSize(width: model.notchSize.width + 2 * Self.earWidth, height: model.notchSize.height)
        // AppKit koordinatı: orijin ana ekranın sol altı. Panel ekranın üst kenarına yapışık.
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    /// Push-to-talk göstergesi: dinlerken ve sonuçta çentik genişler.
    func setVoiceMode(_ mode: NotchModel.VoiceMode) {
        voiceTask?.cancel()
        collapseTask?.cancel()
        guard let panel, let screen = Self.notchScreen() else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            model.voiceMode = mode
            model.isExpanded = false
        }
        let target = frame(expanded: false, on: screen)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
        if mode == .result {
            voiceTask = Task { [weak self] in
                try? await Task.sleep(for: Self.resultDuration)
                guard !Task.isCancelled else { return }
                self?.setVoiceMode(.none)
            }
        }
    }

    private var voiceTask: Task<Void, Never>?

    private func hoverChanged(_ inside: Bool) {
        // Dinleme sırasında fare paneli değiştirmesin.
        guard model.voiceMode == .none else { return }
        collapseTask?.cancel()
        if inside {
            setExpanded(true)
        } else {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.setExpanded(false)
            }
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard let panel, let screen = Self.notchScreen(), model.isExpanded != expanded else { return }
        if expanded { state.permissions.refresh() }
        let target = frame(expanded: expanded, on: screen)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
        withAnimation(.easeInOut(duration: 0.22)) { model.isExpanded = expanded }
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
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Fare girip çıkışını her zaman (pencere odakta değilken de) bildirir. İlk tıklamayı kabul eder.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
