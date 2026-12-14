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

    /// Kindle araç çubuğu metni kaydırdıysa yine aynı sayfa.
    func testShiftedLinesAreSamePage() {
        var shifted = page
        for k in shifted.lines.indices { shifted.lines[k].box.origin.y += 0.03 }
        XCTAssertTrue(page.isSamePage(as: shifted))
    }

    /// Araç çubuğu metni eklendiyse yine aynı sayfa.
    func testToolbarTextIsSamePage() {
        var withToolbar = page
        withToolbar.lines.append(Line(index: 99, text: "Library Aa Search Notes Go to Page 6 Location 120 of 9400",
                                      box: CGRect(x: 0.1, y: 0.9, width: 0.8, height: 0.03), wordRange: 0..<0, role: .body))
        XCTAssertTrue(page.isSamePage(as: withToolbar))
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
