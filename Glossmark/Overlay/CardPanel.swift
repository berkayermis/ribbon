import AppKit
import SwiftUI
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "Card")

/// Açıklama kartının paneli (PLAN §3). Odak almaz: Kindle odakta kalır, ok tuşları çalışır.
@MainActor
final class CardController {
    nonisolated static let margin: CGFloat = 22
    nonisolated static let minimumGap: CGFloat = 240

    private let panel = CardPanel()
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
        let size = host!.fittingSize
        let target = Self.placement(size: size, windowFrame: windowFrame, textBlock: textBlock,
                                    anchor: anchor, screen: Self.screen(containing: windowFrame))

        if isNew || !panel.isVisible {
            panel.setFrame(target.offsetBy(dx: 0, dy: -6), display: true)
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

    // MARK: - Yerleşim (birim testli)

    /// Metin bloğunun solundaki ve sağındaki boşluktan genişini seçer. Kartı ifadenin hizasına koyar.
    /// Boşluk yoksa kart pencerenin sağ kenarına, metnin üstüne biner (PLAN §3: kabul edilebilir).
    nonisolated static func placement(size: CGSize, windowFrame: NSRect, textBlock: NSRect,
                                      anchor: NSRect?, screen: NSRect) -> NSRect {
        let leftGap = textBlock.minX - windowFrame.minX
        let rightGap = windowFrame.maxX - textBlock.maxX
        var x: CGFloat
        if max(leftGap, rightGap) >= size.width + 2 * margin {
            x = rightGap >= leftGap ? textBlock.maxX + margin : textBlock.minX - margin - size.width
        } else {
            x = windowFrame.maxX - size.width - margin
        }
        // AppKit: y yukarı artar. Kartın üstü ifadenin üstüyle hizalı.
        let anchorTop = (anchor ?? textBlock).maxY
        var y = anchorTop - size.height + 4
        let bounds = windowFrame.intersection(screen).insetBy(dx: 8, dy: 8)
        x = min(max(x, bounds.minX), bounds.maxX - size.width)
        y = min(max(y, bounds.minY), bounds.maxY - size.height)
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    private static func screen(containing frame: NSRect) -> NSRect {
        let s = NSScreen.screens.max { a, b in
            a.frame.intersection(frame).width * a.frame.intersection(frame).height
                < b.frame.intersection(frame).width * b.frame.intersection(frame).height
        }
        return s?.visibleFrame ?? frame
    }

    // MARK: - Kapatma: dışarı tıklama, Esc

    private func installDismissMonitors() {
        guard monitors.isEmpty else { return }
        // Fare tıklaması izleme izin gerektirmez.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            let pid = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) ?? -1
            let state = event.cgEvent?.getIntegerValueField(.eventSourceStateID) ?? -1
            let type = event.type.rawValue
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                let loc = NSEvent.mouseLocation
                if !self.panel.frame.contains(loc) {
                    self.close(reason: "outside click type \(type) srcPid \(pid) srcState \(state) at \(Int(loc.x)),\(Int(loc.y))")
                }
            }
        }) { monitors.append(m) }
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
        sharingType = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
