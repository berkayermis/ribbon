import CoreGraphics
import XCTest
@testable import Glossmark

final class PushToTalkHotkeyTests: XCTestCase {
    func testShiftAloneTriggers() {
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskShift]), .shiftAlone)
        // Caps Lock açıkken de çalışsın.
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskShift, .maskAlphaShift]), .shiftAlone)
    }

    func testShiftWithOtherModifiersDoesNot() {
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskShift, .maskCommand]), .shiftWithOthers)
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskShift, .maskAlternate]), .shiftWithOthers)
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskShift, .maskControl]), .shiftWithOthers)
    }

    func testNoShiftIsReleased() {
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: []), .released)
        XCTAssertEqual(PushToTalkHotkey.evaluate(flags: [.maskCommand]), .released)
    }
}
