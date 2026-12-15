import AppKit
import SwiftUI
import os

private let log = Logger(subsystem: "com.berkayermis.ribbon", category: "Card")

/// Açıklama kartının paneli (PLAN §3). Odak almaz: Kindle odakta kalır, ok tuşları çalışır.
@MainActor
final class CardController {

    private let panel = CardPanel()
    private var occlusionObserver: Any?

    init() {
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main
        ) { [panel] _ in
            MainActor.assumeIsolated {
                log.info("card occlusion visible=\(panel.occlusionState.contains(.visible)) onScreen=\(panel.isVisible) alpha=\(panel.alphaValue) frame=\(Int(panel.frame.minX)),\(Int(panel.frame.minY)),\(Int(panel.frame.width))x\(Int(panel.frame.height))")
            }
        }
    }
    private var host: FirstMouseHostingView<CardView>?
    private var content: CardContent?
    private var monitors: [Any] = []
    private var escTimer: Timer?
    var onClose: (() -> Void)?

    var isVisible: Bool { content != nil }
    var frame: NSRect { panel.frame }

    /// Kartı göster veya içeriğini güncelle.
    /// - Parameters:
    ///   - windowFrame: Kindle penceresi (AppKit).
    ///   - textBlock: Ana metin bloğu (AppKit).
    ///   - anchor: Vurgulanan ifadenin ilk satırı (AppKit). Yoksa metin bloğunun üstü.
    func show(_ content: CardContent, windowFrame: NSRect, textBlock: NSRect, anchor: NSRect?) {
        let isNew = self.content?.id != content.id
        self.content = content
        let view = CardView(content: content) { [weak self] in self?.close(reason: "x button") }
        if let host {
            host.rootView = view
        } else {
            let h = FirstMouseHostingView(rootView: view)
            h.sizingOptions = []
            panel.contentView = h
            host = h
        }
        // Boyutu pencereye bağlı olmayan ayrı bir görünümle ölç. Pencereye bağlı host `sizingOptions = []`
        // olduğu için `fittingSize` 0×0 döner; kart görünmez olurdu.
        let size = Self.measure(view)
        let screen = Self.screen(for: windowFrame)
        let target = Self.hangingPlacement(size: size, screenFrame: screen?.frame ?? windowFrame,
                                           topInset: screen.map(Self.topInset) ?? 0)

        log.info("card show new=\(isNew) size=\(Int(size.width))x\(Int(size.height)) target=\(Int(target.minX)),\(Int(target.minY)) panelVisible=\(self.panel.isVisible) alpha=\(self.panel.alphaValue)")
        if isNew || !panel.isVisible {
            panel.setFrame(target.offsetBy(dx: 0, dy: 10), display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(target, display: true)
            }
            installDismissMonitors()
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            }
        }
    }

    func close(reason: String = "program") {
        guard content != nil else { return }
        log.info("card closed: \(reason, privacy: .public)")
        content = nil
        removeDismissMonitors()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // Kapanırken kart yeniden açıldıysa gizleme.
                guard let self, self.content == nil else { return }
                self.panel.orderOut(nil)
            }
        })
        onClose?()
    }

    static func measure(_ view: CardView) -> CGSize {
        let probe = NSHostingView(rootView: view)
        let s = probe.fittingSize
        return CGSize(width: max(s.width, CardView.width + 2 * CardView.shadowInset), height: max(s.height, 60))
    }

    // MARK: - Yerleşim (birim testli)

    /// Kart çentiğin (çentik yoksa menü çubuğunun) tam altında, ekranın ortasında asılı durur.
    /// Panelin üstündeki ayraç parçası çentikteki ayraca bağlanır.
    nonisolated static func hangingPlacement(size: CGSize, screenFrame: NSRect, topInset: CGFloat) -> NSRect {
        NSRect(x: (screenFrame.midX - size.width / 2).rounded(),
               y: (screenFrame.maxY - topInset - size.height).rounded(),
               width: size.width, height: size.height)
    }

    /// Çentikli ekranda çentiğin yüksekliği, ötekilerde menü çubuğunun yüksekliği.
    static func topInset(_ screen: NSScreen) -> CGFloat {
        if screen.safeAreaInsets.top > 0 { return screen.safeAreaInsets.top }
        return screen.frame.maxY - screen.visibleFrame.maxY
    }

    /// Kindle penceresinin en çok bulunduğu ekran.
    static func screen(for frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.frame.intersection(frame).width * a.frame.intersection(frame).height
                < b.frame.intersection(frame).width * b.frame.intersection(frame).height
        }
    }

    // MARK: - Kapatma: Esc

    private func installDismissMonitors() {
        guard escTimer == nil else { return }
        // Dışarı tıklama kartı KAPATMAZ: okurken Kindle'a tıklamak (odağı geri almak, sayfa çevirmek)
        // kartı yok etmemeli. Kart ×, Esc, sayfa değişimi ve yeni soru ile kapanır.
        // Esc: sadece Esc tuşunun durumu okunur (kart açıkken).
        escTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if CGEventSource.keyState(.combinedSessionState, key: 0x35) { self?.close(reason: "esc") }
            }
        }
    }

    private func removeDismissMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        escTimer?.invalidate()
        escTimer = nil
    }
}

final class CardPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        followRecordingSetting()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
