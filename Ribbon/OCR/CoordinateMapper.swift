import AppKit

/// Tüm koordinat dönüşümleri burada (PLAN §3 "ilk hata kaynağı").
///
/// Üç koordinat sistemi:
/// 1. **Normalize kutu** (PageModel): pencere görüntüsüne göre 0–1, orijin sol üst.
///    (Vision'ın sol alt orijinli kutuları OCRService'te bir kez çevrilir.)
/// 2. **CG global**: `SCWindow.frame`, nokta, orijin ana ekranın sol üstü, y aşağı artar.
/// 3. **AppKit global**: `NSWindow.frame`, nokta, orijin ana ekranın sol altı, y yukarı artar.
///
/// Retina ölçeği normalize kutularda yoktur; görüntü piksel boyutu dönüşüme girmez.
struct CoordinateMapper: Sendable, Equatable {
    /// Kindle penceresi, CG global.
    var windowFrame: CGRect
    /// Ana ekranın (orijini 0,0 olan) yüksekliği.
    var primaryScreenHeight: CGFloat

    @MainActor
    static func current(windowFrame: CGRect) -> CoordinateMapper {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.screens.first
        return CoordinateMapper(windowFrame: windowFrame, primaryScreenHeight: primary?.frame.height ?? 0)
    }

    /// Vision kutusu (sol alt orijin) → normalize sol üst orijin.
    static func flipVisionBox(_ b: CGRect) -> CGRect {
        CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
    }

    /// Normalize kutu → CG global.
    func cgRect(_ box: CGRect) -> CGRect {
        CGRect(x: windowFrame.minX + box.minX * windowFrame.width,
               y: windowFrame.minY + box.minY * windowFrame.height,
               width: box.width * windowFrame.width,
               height: box.height * windowFrame.height)
    }

    /// CG global → AppKit global.
    func appKitRect(fromCG r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryScreenHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Normalize kutu → AppKit global.
    func appKitRect(_ box: CGRect) -> CGRect { appKitRect(fromCG: cgRect(box)) }

    /// Kindle penceresinin AppKit frame'i. Overlay paneli tam buraya konur.
    var appKitWindowFrame: CGRect { appKitRect(fromCG: windowFrame) }

    /// Normalize kutu → overlay panelinin içindeki **flipped** görünüm koordinatı.
    func viewRect(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX * windowFrame.width, y: box.minY * windowFrame.height,
               width: box.width * windowFrame.width, height: box.height * windowFrame.height)
    }
}
