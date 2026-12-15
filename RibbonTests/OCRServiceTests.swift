import AppKit
import XCTest
@testable import Ribbon

final class OCRServiceTests: XCTestCase {

    func testChartPageIsNotSensitive() throws {
        let page = try OCRService.recognize(try Self.fixtureImage("sample-chart.png"))
        // Yıl ekseni okunmalı; okunmazsa bu test kart kuralını sınamamış olur.
        for year in ["2000", "2005", "2010", "2015"] { XCTAssertTrue(page.fullText.contains(year), year) }
        XCTAssertFalse(page.containsSecrets, "grafik sayfası gizli bilgi sayıldı")
    }

    static func fixtureImage(_ name: String = "sample-page.png") throws -> CGImage {
        // Testler kök dizindeki fixture'ı kullanır (kopyası tutulmaz).
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(name)")
        let data = try Data(contentsOf: url)
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw NSError(domain: "fixture", code: 1)
        }
        return img
    }

    static let page: PageModel = {
        try! OCRService.recognize(try! fixtureImage())
    }()

    func testProgressParsing() {
        XCTAssertEqual(PageModel.parseProgress("Page 140 of 560") ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(PageModel.parseProgress("Location 1200 of 9000 · 13%") ?? -1, 0.13, accuracy: 0.0001)
        XCTAssertNil(PageModel.parseProgress("12 mins left in chapter"))
    }

    func testHeaderAndFooter() {
        let page = Self.page
        XCTAssertEqual(page.title, "THE LONG BET")
        XCTAssertEqual(page.pageNumber, 2)
        XCTAssertEqual(page.progress ?? -1, 2.0 / 560, accuracy: 0.0001)
        XCTAssertFalse(page.fullText.contains("Page 2 of 560"))
        XCTAssertFalse(page.fullText.contains("THE LONG BET"))
        XCTAssertFalse(page.containsSecrets)
    }

    func testBodyTextContainsKeyTerms() {
        let text = Self.page.fullText
        for term in ["DraftKings", "Las Vegas", "Global Poker Index", "Nash equilibria",
                     "World Series of Poker", "South Florida", "Bahamas", "expected value",
                     "marginal utility", "the River", "Oxford"] {
            XCTAssertTrue(text.contains(term), "eksik: \(term)")
        }
        XCTAssertEqual(Self.page.bodyLines.count, 24, "ana metin 24 satır")
    }

    /// Kelime kutuları fixture'da elle ölçülen piksel konumlarına oturmalı.
    func testWordBoxesMatchPixels() throws {
        let page = Self.page
        let W = page.imageSize.width, H = page.imageSize.height
        func pixelBox(_ text: String) throws -> CGRect {
            let w = try XCTUnwrap(page.words.first { $0.text.hasPrefix(text) }, text)
            return CGRect(x: w.box.minX * W, y: w.box.minY * H, width: w.box.width * W, height: w.box.height * H)
        }
        // Beklenen konumlar: tools/make-fixtures.swift çizerken yazdırır (fixtures/sample-page.png, 1911×965).
        let draft = try pixelBox("DraftKings")
        XCTAssertEqual(draft.minX, 634, accuracy: 8)
        XCTAssertEqual(draft.midY, 337, accuracy: 6)
        XCTAssertEqual(draft.width, 102, accuracy: 12)

        let first = try pixelBox("more")
        XCTAssertEqual(first.minX, 299, accuracy: 6)
        XCTAssertEqual(first.midY, 73, accuracy: 6)

        let nash = try pixelBox("Nash")
        XCTAssertEqual(nash.minX, 909, accuracy: 8)
        XCTAssertEqual(nash.midY, 667, accuracy: 6)
    }

    func testEveryWordBoxInsideImageAndOnItsLine() {
        for w in Self.page.words {
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(w.box), w.text)
            let line = Self.page.lines[w.lineIndex]
            XCTAssertLessThan(abs(w.box.midY - line.box.midY), line.box.height * 0.6, w.text)
        }
    }

    func testHashIsStable() throws {
        let again = try OCRService.recognize(try Self.fixtureImage())
        XCTAssertEqual(again.hash, Self.page.hash)
        XCTAssertEqual(Self.page.hash.count, 64)
    }

    func testOCRSpeed() throws {
        let img = try Self.fixtureImage()
        measure { _ = try? OCRService.recognize(img) }
    }
}

/// Kutuları fixture'ın üstüne çizer ve PNG kaydeder (sadece fixture; canlı yakalamalar diske yazılmaz).
/// Çıktı yolu: RIBBON_DEBUG_PNG ortam değişkeni verilirse oraya yazılır.
final class OCRDebugRenderTests: XCTestCase {
    func testRenderDebugBoxes() throws {
        guard let out = ProcessInfo.processInfo.environment["RIBBON_DEBUG_PNG"] else {
            throw XCTSkip("RIBBON_DEBUG_PNG verilmedi")
        }
        let img = try OCRServiceTests.fixtureImage()
        let page = OCRServiceTests.page
        let W = CGFloat(img.width), H = CGFloat(img.height)
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setLineWidth(1)
        for w in page.words {
            let role = page.lines[w.lineIndex].role
            let color: CGColor = role == .body ? CGColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)
                : CGColor(red: 0.2, green: 0.8, blue: 1, alpha: 1)
            ctx.setStrokeColor(color)
            // CGContext orijini sol alt.
            ctx.stroke(CGRect(x: w.box.minX * W, y: (1 - w.box.maxY) * H, width: w.box.width * W, height: w.box.height * H))
        }
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }
}
