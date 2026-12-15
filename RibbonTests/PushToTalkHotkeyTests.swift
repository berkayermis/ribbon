import CoreGraphics
import XCTest
@testable import Ribbon

final class PushToTalkHotkeyTests: XCTestCase {
    let shift = TalkKey.shift

    func testShiftAlone() {
        XCTAssertEqual(shift.evaluate(flags: [.maskShift], keyIsDown: false), .alone)
        // Caps Lock açık olsa da Shift tek başına sayılır.
        XCTAssertEqual(shift.evaluate(flags: [.maskShift, .maskAlphaShift], keyIsDown: false), .alone)
    }

    func testShiftWithOthers() {
        XCTAssertEqual(shift.evaluate(flags: [.maskShift, .maskCommand], keyIsDown: false), .withOthers)
        XCTAssertEqual(shift.evaluate(flags: [.maskShift, .maskAlternate], keyIsDown: false), .withOthers)
        XCTAssertEqual(shift.evaluate(flags: [.maskShift, .maskControl], keyIsDown: false), .withOthers)
    }

    func testReleased() {
        XCTAssertEqual(shift.evaluate(flags: [], keyIsDown: false), .released)
        XCTAssertEqual(shift.evaluate(flags: [.maskCommand], keyIsDown: false), .released)
    }

    func testOptionKey() {
        let option = TalkKey.from(keyCode: 61, isModifierEvent: true)!   // sağ Option
        XCTAssertEqual(option.displayName, "⌥ Option")
        XCTAssertEqual(option.evaluate(flags: [.maskAlternate], keyIsDown: false), .alone)
        XCTAssertEqual(option.evaluate(flags: [.maskShift], keyIsDown: false), .released)
    }

    func testFunctionKey() {
        let f5 = TalkKey.from(keyCode: 96, isModifierEvent: false)!
        XCTAssertEqual(f5.displayName, "F5")
        XCTAssertEqual(f5.evaluate(flags: [], keyIsDown: true), .alone)
        XCTAssertEqual(f5.evaluate(flags: [.maskCommand], keyIsDown: true), .withOthers)
        XCTAssertEqual(f5.evaluate(flags: [], keyIsDown: false), .released)
    }

    func testReservedKeysAreRejected() {
        for code: UInt16 in [49, 53, 36, 123, 124, 125, 126] {
            XCTAssertNil(TalkKey.from(keyCode: code, isModifierEvent: false), "\(code)")
        }
    }

    func testCodable() throws {
        let f5 = TalkKey.from(keyCode: 96, isModifierEvent: false)!
        XCTAssertEqual(try JSONDecoder().decode(TalkKey.self, from: JSONEncoder().encode(f5)), f5)
    }
}

final class QuestionContinuationTests: XCTestCase {
    func testJoin() {
        XCTAssertEqual(AppState.joinQuestion(prefix: "what is that", "downfall?"), "what is that downfall?")
        XCTAssertEqual(AppState.joinQuestion(prefix: "", " downfall "), "downfall")
        XCTAssertEqual(AppState.joinQuestion(prefix: "where is", ""), "where is")
    }
}
