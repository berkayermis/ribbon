import XCTest
@testable import Glossmark

final class QuestionParserTests: XCTestCase {
    func testPlanQuestions() {
        let cases: [(String, String)] = [
            ("Where is Las Vegas located?", "Las Vegas"),
            ("What is DraftKings?", "DraftKings"),
            ("Who is Nash?", "Nash"),
            ("What is the Global Poker Index?", "the Global Poker Index"),
            ("What does the River mean?", "the River"),
            ("Who are Oxford philosophers?", "Oxford philosophers"),
            ("Who is Alex Karp?", "Alex Karp"),
            ("Tell me about expected value", "expected value"),
            ("Explain marginal utility.", "marginal utility"),
            ("where's the Bahamas", "the Bahamas"),
            ("What's DraftKings", "DraftKings"),
        ]
        for (q, expected) in cases {
            XCTAssertEqual(QuestionParser.phrase(from: q), expected, q)
        }
    }
}
