import AppKit
import Observation
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "PagePipeline")

/// Yakalama → değişiklik kontrolü → OCR → PageModel döngüsü (PLAN §3).
@MainActor @Observable
final class PagePipeline {
    /// Kindle bulunduğunda yakalama aralığı.
    static let activeInterval: Duration = .milliseconds(350)
    /// Ekranda işaret veya kart varken: sayfa çevrilince hemen silinsin.
    static let attentiveInterval: Duration = .milliseconds(150)
    /// Kindle bulunamadığında arama aralığı.
    static let idleInterval: Duration = .seconds(2)
    /// Bu farkın altında görüntü aynı sayılır, OCR çalışmaz.
    static let diffThreshold = 1.5
    /// Bu farkın üstünde (sayfa çevirme gibi büyük değişim) işaretler OCR beklenmeden söner.
    /// Kindle araç çubuğu gibi küçük değişimler bunun altında kalır.
    static let bigChangeThreshold = 6.0

    private(set) var page: PageModel?
    /// Sayfanın yakalandığı andaki Kindle penceresi.
    private(set) var window: KindleWindowTracker.KindleWindow?
    private(set) var lastOCRDuration: Duration?
    /// Sayfa değişince artar (yeni hash).
    private(set) var pageChangeCount = 0

    /// Yeni sayfa veya pencere konumu değişince çağrılır.
    @ObservationIgnored var onUpdate: (() -> Void)?
    /// Görüntü değişti, OCR henüz bitmedi. İşaretler hemen gizlenir.
    @ObservationIgnored var onVisualChange: (() -> Void)?
    /// Ekranda işaret/kart varken `true`: daha sık yakalanır.
    @ObservationIgnored var isAttentive = false

    @ObservationIgnored private let tracker: KindleWindowTracker
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastThumb: [UInt8]?
    @ObservationIgnored private var captureNow = false

    init(tracker: KindleWindowTracker) {
        self.tracker = tracker
    }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let found = await self.tick()
                let interval = !found ? Self.idleInterval
                    : (self.isAttentive ? Self.attentiveInterval : Self.activeInterval)
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Bir sonraki turda değişiklik kontrolünü atla ve OCR yap (push-to-talk, M2).
    func requestFreshCapture() { captureNow = true }

    /// Bir tur. Kindle bulunduysa `true`.
    private func tick() async -> Bool {
        await tracker.refresh()
        guard case .found(let kw) = tracker.status, let scw = tracker.scWindow, kw.isOnScreen else {
            if page != nil || window != nil {
                page = nil
                window = nil
                lastThumb = nil
                onUpdate?()
            }
            return false
        }

        let image: CGImage
        do {
            image = try await PageCapture.capture(scw)
        } catch {
            log.error("capture failed: \(error.localizedDescription, privacy: .public)")
            return true
        }

        let frameChanged = window?.frame != kw.frame
        window = kw

        let thumb = ImageDiff.thumbnail(image)
        let diff = lastThumb.map { ImageDiff.difference($0, thumb) } ?? .infinity
        if !captureNow, page != nil, diff < Self.diffThreshold {
            if frameChanged { onUpdate?() }
            return true
        }
        if page != nil, lastThumb != nil, diff >= Self.bigChangeThreshold, !frameChanged { onVisualChange?() }
        captureNow = false
        lastThumb = thumb

        let start = ContinuousClock.now
        let result = await Task.detached(priority: .userInitiated) {
            try? OCRService.recognize(image)
        }.value
        lastOCRDuration = ContinuousClock.now - start

        guard let result else { return true }
        if let current = page, current.isSamePage(as: result) {
            // Aynı sayfa (OCR gürültüsü, araç çubuğu, metnin kayması): yeni kutuları al ama sayfa
            // kimliğini (hash) koru. Kart kapanmaz; vurgu yeni düzende yeniden bulunur.
            var adopted = result
            adopted.hash = current.hash
            adopted.title = result.title ?? current.title
            adopted.pageNumber = result.pageNumber ?? current.pageNumber
            adopted.progress = result.progress ?? current.progress
            page = adopted
            onUpdate?()
            return true
        }
        pageChangeCount += 1
        log.info("page changed: \(result.words.count) words, page \(result.pageNumber ?? -1), diff \(String(format: "%.1f", diff), privacy: .public), ocr \(self.lastOCRDuration?.description ?? "?", privacy: .public)")
        page = result
        onUpdate?()
        return true
    }
}
