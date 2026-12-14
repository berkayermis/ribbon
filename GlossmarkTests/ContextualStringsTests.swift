import XCTest
@testable import Glossmark

final class ContextualStringsTests: XCTestCase {

    func testFixtureProperNouns() {
        let strings = ContextualStrings.from(page: OCRServiceTests.page)
        for expected in ["DraftKings", "Las Vegas", "Global Poker Index", "Nash", "Bahamas",
                         "South Florida", "World Series", "Oxford", "River"] {
            XCTAssertTrue(strings.contains(expected), "eksik: \(expected) — \(strings)")
        }
        for unwanted in ["The", "But", "I", "My"] {
            XCTAssertFalse(strings.contains(unwanted), "gereksiz: \(unwanted)")
        }
        XCTAssertLessThanOrEqual(strings.count, ContextualStrings.limit)
    }

    func testRedactedPageGivesNothing() {
        var page = PageModel.empty
        page.containsSecrets = true
        XCTAssertTrue(ContextualStrings.from(page: page).isEmpty)
    }
}
