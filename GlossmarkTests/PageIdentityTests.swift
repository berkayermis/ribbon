import XCTest
@testable import Glossmark

final class PageIdentityTests: XCTestCase {
    let page = OCRServiceTests.page

    /// Aynı sayfanın OCR'ı bir iki kelime farklı çıkarsa yine aynı sayfa.
    func testOCRNoiseIsSamePage() {
        var noisy = page
        let i = noisy.lines.firstIndex { $0.role == .body }!
        noisy.lines[i].text = noisy.lines[i].text.replacingOccurrences(of: "money", with: "monev")
        let j = noisy.lines.lastIndex { $0.role == .body }!
        noisy.lines[j].text += " [*1]"
        XCTAssertTrue(page.isSamePage(as: noisy))
    }

    /// Bir satır eksik/fazla (araç çubuğu kapattı) yine aynı sayfa.
    func testMissingLineIsSamePage() {
        var partial = page
        partial.lines.removeLast(3)
        XCTAssertTrue(page.isSamePage(as: partial))
    }

    /// Satırlar kaydıysa (metin yeniden aktı) yeni sayfa.
    func testReflowIsNewPage() {
        var shifted = page
        for k in shifted.lines.indices { shifted.lines[k].box.origin.y += 0.03 }
        XCTAssertFalse(page.isSamePage(as: shifted))
    }

    /// Farklı metin yeni sayfa.
    func testDifferentTextIsNewPage() {
        var other = page
        for k in other.lines.indices where other.lines[k].role == .body {
            other.lines[k].text = "Completely different sentence number \(k) about something else entirely."
        }
        XCTAssertFalse(page.isSamePage(as: other))
    }
}
