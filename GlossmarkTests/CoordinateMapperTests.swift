import XCTest
@testable import Glossmark

final class CoordinateMapperTests: XCTestCase {

    func testFlipVisionBox() {
        // Vision: sol alt orijin. Görüntünün en altındaki kutu → sol üst orijinde en altta.
        let flipped = CoordinateMapper.flipVisionBox(CGRect(x: 0.1, y: 0.0, width: 0.2, height: 0.1))
        XCTAssertEqual(flipped, CGRect(x: 0.1, y: 0.9, width: 0.2, height: 0.1))
    }

    /// Kindle ana ekranda tam ekran (MacBook 1728×1117).
    func testFullScreenOnPrimary() {
        let m = CoordinateMapper(windowFrame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
                                 primaryScreenHeight: 1117)
        let box = CGRect(x: 0.5, y: 0.25, width: 0.1, height: 0.02)
        XCTAssertEqual(m.cgRect(box), CGRect(x: 864, y: 279.25, width: 172.8, height: 22.34))
        // AppKit: y = 1117 - (279.25 + 22.34)
        let ak = m.appKitRect(box)
        XCTAssertEqual(ak.minY, 815.41, accuracy: 0.001)
        XCTAssertEqual(m.appKitWindowFrame, CGRect(x: 0, y: 0, width: 1728, height: 1117))
    }

    /// Taşınmış pencere: CG'de üstten 100, soldan 200.
    func testMovedWindow() {
        let m = CoordinateMapper(windowFrame: CGRect(x: 200, y: 100, width: 800, height: 600),
                                 primaryScreenHeight: 1117)
        XCTAssertEqual(m.appKitWindowFrame, CGRect(x: 200, y: 417, width: 800, height: 600))
        let ak = m.appKitRect(CGRect(x: 0, y: 0, width: 1, height: 0.1))
        // Pencerenin en üst şeridi: AppKit'te pencerenin üst kenarına yapışık.
        XCTAssertEqual(ak.maxY, m.appKitWindowFrame.maxY, accuracy: 0.001)
    }

    /// Harici monitör ana ekranın üstünde (CG'de negatif y) ve solunda (negatif x).
    func testExternalMonitorAboveAndLeft() {
        let m = CoordinateMapper(windowFrame: CGRect(x: -1920, y: -1080, width: 1920, height: 1080),
                                 primaryScreenHeight: 1117)
        XCTAssertEqual(m.appKitWindowFrame, CGRect(x: -1920, y: 1117, width: 1920, height: 1080))
    }

    /// Retina ölçeği normalize kutuları değiştirmez: aynı kutu, aynı nokta.
    func testScaleIndependent() {
        let m = CoordinateMapper(windowFrame: CGRect(x: 0, y: 0, width: 1000, height: 500), primaryScreenHeight: 1000)
        XCTAssertEqual(m.viewRect(CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)),
                       CGRect(x: 100, y: 100, width: 300, height: 200))
    }
}

@MainActor
final class CoverageTests: XCTestCase {
    let kindle = CGRect(x: 100, y: 100, width: 800, height: 600)

    func testNothingAbove() {
        XCTAssertEqual(OverlayController.coveredFraction(of: kindle, by: []), 0)
    }

    func testFullyCovered() {
        XCTAssertEqual(OverlayController.coveredFraction(of: kindle, by: [CGRect(x: 0, y: 0, width: 2000, height: 2000)]), 1)
    }

    func testSideBySide() {
        // Paradev yanında duruyor, Kindle'a değmiyor.
        XCTAssertEqual(OverlayController.coveredFraction(of: kindle, by: [CGRect(x: 900, y: 0, width: 600, height: 900)]), 0)
    }

    func testHalfCovered() {
        let f = OverlayController.coveredFraction(of: kindle, by: [CGRect(x: 500, y: 0, width: 1000, height: 2000)])
        XCTAssertEqual(f, 0.5, accuracy: 0.05)
    }
}

@MainActor
final class CardSizeTests: XCTestCase {
    /// Kart hiçbir zaman 0×0 ölçülmemeli (cevap gelince görünmez oluyordu).
    func testCardMeasuresRealSize() {
        let loading = CardContent(provisionalTitle: "Las Vegas", status: .loading)
        let size = CardController.measure(CardView(content: loading, onClose: {}))
        XCTAssertEqual(size.width, CardView.width + 2 * CardView.shadowInset, accuracy: 1)
        XCTAssertGreaterThan(size.height, 60)
    }
}


final class LensTests: XCTestCase {
    func testLensClosesNearCloseButton() {
        let x = CardView.shadowInset + CardView.width - 28
        let y = CardView.stubHeight + 24
        XCTAssertTrue(CardController.isNearCloseButton(CGPoint(x: x, y: y), flipped: true, height: 400))
        XCTAssertFalse(CardController.isNearCloseButton(CGPoint(x: 120, y: 200), flipped: true, height: 400))
        // Ters çevrilmemiş görünümde aynı nokta alttan ölçülür.
        XCTAssertTrue(CardController.isNearCloseButton(CGPoint(x: x, y: 400 - y), flipped: false, height: 400))
    }
}
