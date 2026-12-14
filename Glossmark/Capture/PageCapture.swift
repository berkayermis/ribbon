import CoreGraphics
import ScreenCaptureKit

/// Sadece Kindle penceresini yakalar. Glossmark'ın kendi panelleri görüntüye girmez.
/// Görüntü bellekte kalır; diske yazılmaz, gönderilmez.
enum PageCapture {
    enum CaptureError: Error { case notKindle }

    @MainActor
    static func capture(_ window: SCWindow) async throws -> CGImage {
        // Derin savunma: tek pencere filtresi kurulmadan önce sahibi bir kez daha denetlenir.
        guard let app = window.owningApplication,
              CaptureGuard.isAllowedKindle(bundleID: app.bundleIdentifier, applicationName: app.applicationName)
        else { throw CaptureError.notKindle }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = max(1, Int(filter.contentRect.width * scale))
        config.height = max(1, Int(filter.contentRect.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.capturesAudio = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

/// Ucuz değişiklik kontrolü: 64×64 gri tona küçült, ortalama mutlak farkı al (PLAN §3).
enum ImageDiff {
    static let side = 64

    static func thumbnail(_ image: CGImage) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: side * side)
        buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return buf
    }

    /// 0–255 arası ortalama fark.
    static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var sum = 0
        for i in a.indices { sum += abs(Int(a[i]) - Int(b[i])) }
        return Double(sum) / Double(a.count)
    }
}
