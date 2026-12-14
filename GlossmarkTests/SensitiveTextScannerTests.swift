import XCTest
@testable import Glossmark

final class SensitiveTextScannerTests: XCTestCase {

    func testDetectsSensitivePatterns() {
        let samples = [
            "key: sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345",
            "AKIAIOSFODNN7EXAMPLE",
            "ghp_abcdefghijklmnopqrstuvwxyz0123456789",
            "-----BEGIN OPENSSH PRIVATE KEY-----",
            "Password: hunter2",
            "şifre = 1234abcd",
            "card 4111 1111 1111 1111",
        ]
        for s in samples { XCTAssertTrue(SensitiveTextScanner.containsSensitive(s), s) }
    }

    func testBookTextIsClean() {
        let text = "players in the 2023 World Series of Poker Main Event. I also taught myself to become a sports bettor, making almost $2 million worth of bets."
        XCTAssertFalse(SensitiveTextScanner.containsSensitive(text))
    }

    /// Kart numarası daha uzun bir rakam dizisinin içinde de bulunmalı.
    func testCardInsideLongerDigitRun() {
        XCTAssertTrue(SensitiveTextScanner.containsSensitive("ref 9 4111 1111 1111 1111 7"))
        XCTAssertTrue(SensitiveTextScanner.containsSensitive("00004111111111111111"))
    }

    func testLuhn() {
        XCTAssertTrue(SensitiveTextScanner.luhn([4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]))
        XCTAssertFalse(SensitiveTextScanner.luhn([1, 2, 3, 4, 5, 6, 7, 8, 9, 0, 1, 2, 3]))
    }
}
