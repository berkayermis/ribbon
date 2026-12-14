import XCTest
@testable import Glossmark

final class ClaudeBridgeTests: XCTestCase {

    func testSchemaIsValidJSON() throws {
        let obj = try JSONSerialization.jsonObject(with: Data(Schemas.glossJSON.utf8)) as? [String: Any]
        let required = obj?["required"] as? [String]
        XCTAssertEqual(Set(required ?? []), ["anchor", "anchor_found_on_page", "kind", "title", "summary",
                                              "in_this_book", "place_query"])
    }

    func testDecodeStructuredAndFallbackText() {
        let json = #"{"anchor":"DraftKings","anchor_found_on_page":true,"kind":"org","title":"DraftKings","summary":"A sports betting company.","in_this_book":"It banned the author.","place_query":null}"#
        let a = CLIBridge.decode(.init(isError: false, text: nil, structured: Data(json.utf8)))
        XCTAssertEqual(a?.kind, .org)
        XCTAssertNil(a?.placeQuery)
        let b = CLIBridge.decode(.init(isError: false, text: "Here: \(json) done", structured: nil))
        XCTAssertEqual(b?.anchor, "DraftKings")
        XCTAssertNil(CLIBridge.decode(.init(isError: false, text: "no json", structured: nil)))
    }

    func testErrorClassification() {
        XCTAssertEqual(ClaudeError.classify("Invalid API key · Please run /login"), .notLoggedIn)
        XCTAssertEqual(ClaudeError.classify("Claude AI usage limit reached|1700000000"), .rateLimited)
        if case .failed = ClaudeError.classify("something else") {} else { XCTFail() }
    }

    func testPromptHasNumberedBodyLinesOnly() {
        let prompt = Prompts.question("What is DraftKings?", page: OCRServiceTests.page)
        XCTAssertTrue(prompt.contains("1| more and more money."))
        XCTAssertTrue(prompt.contains("Page: 2"))
        XCTAssertFalse(prompt.contains("Page 2 of 560"), "alt bilgi gönderilmez")
        XCTAssertFalse(SensitiveTextScanner.containsSensitive(prompt))
    }

    func testSensitivePromptIsRefusedBeforeSending() async {
        do {
            _ = try await CLIBridge().ask("Password: hunter2")
            XCTFail("gönderilmemeliydi")
        } catch {
            XCTAssertEqual(error as? ClaudeError, .sensitiveContent)
        }
    }

    func testCardHangsUnderNotchCentered() {
        let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let r = CardController.hangingPlacement(size: CGSize(width: 376, height: 300), screenFrame: screen, topInset: 32)
        XCTAssertEqual(r.midX, screen.midX, accuracy: 1, "kart çentiğin ortasında")
        XCTAssertEqual(r.maxY, 1117 - 32, accuracy: 1, "kartın üstü çentiğin altında")
    }

    func testCardHangsOnSecondScreen() {
        let screen = NSRect(x: 1728, y: 200, width: 1920, height: 1080)
        let r = CardController.hangingPlacement(size: CGSize(width: 376, height: 300), screenFrame: screen, topInset: 25)
        XCTAssertEqual(r.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(r.maxY, screen.maxY - 25, accuracy: 1)
    }
}

/// PLAN §10 kabul testleri, gerçek `claude` ile. Abonelik kotası harcar:
/// sadece GLOSSMARK_LIVE_CLAUDE=1 verilirse çalışır.
final class ClaudeLiveTests: XCTestCase {
    func testPlanQuestions() async throws {
        guard ProcessInfo.processInfo.environment["GLOSSMARK_LIVE_CLAUDE"] == "1" else {
            throw XCTSkip("GLOSSMARK_LIVE_CLAUDE=1 verilmedi")
        }
        let page = OCRServiceTests.page
        let bridge = CLIBridge()
        await bridge.prewarm()
        let cases: [(String, String?, Gloss.Kind?)] = [
            ("Where is Las Vegas located?", "las vegas", .place),
            ("What is DraftKings?", "draftkings", .org),
            ("Who is Nash?", "nash equilibria", nil),
            ("What is the Global Poker Index?", "global poker index", nil),
            ("What does the River mean?", "the river", nil),
            ("Who are Oxford philosophers?", "oxford philosophers", nil),
            ("Who is Alex Karp?", nil, .person),
        ]
        for (q, anchor, kind) in cases {
            let start = Date()
            let g = try await bridge.ask(Prompts.question(q, page: page))
            let secs = Date().timeIntervalSince(start)
            print(String(format: "LIVE %.1fs | %@ -> anchor=%@ found=%@ kind=%@ place=%@", secs, q, g.anchor,
                         String(g.anchorFoundOnPage), g.kind.rawValue, g.placeQuery ?? "nil"))
            print("  summary:", g.summary)
            print("  in_this_book:", g.inThisBook)
            // Uygulamanın son kararı: yerel eşleşme + Claude'un anchor'ı.
            let phrase = QuestionParser.phrase(from: q)
            let local = LocalMatcher.match(phrase: phrase, in: page)
            let exact = local.map { TextNormalizer.normalize($0.text).contains(TextNormalizer.normalize(phrase)) } ?? false
            let final = QueryCoordinator.resolveAnchor(local: local, localIsExact: exact, gloss: g, page: page)
            if let anchor {
                XCTAssertTrue(g.anchorFoundOnPage, q)
                XCTAssertEqual(final.map { TextNormalizer.normalize($0.text) }, anchor, "\(q): claude=\(g.anchor)")
            } else {
                XCTAssertFalse(g.anchorFoundOnPage, q)
                XCTAssertNil(final, "\(q): vurgu olmamalı")
            }
            if let kind { XCTAssertEqual(g.kind, kind, q) }
            XCTAssertLessThan(secs, 6, "\(q) yavaş")
            // Kullanıcının hook'u veya CLAUDE.md'si cevaba karışmamalı.
            for leak in ["✅", "✋", "👀", "🏃", "Bitti", "Senden:", "Kontrol et"] {
                XCTAssertFalse(g.summary.contains(leak) || g.inThisBook.contains(leak), "hook sızıntısı: \(leak)")
            }
        }
    }
}


/// Zaman aşımı regresyonu: 1. isteğin sayacı, sonra gelen 2. isteği iptal etmemeli.
final class CLISessionTimeoutTests: XCTestCase {
    func testOldTimerDoesNotCancelNewerRequest() async throws {
        // Sahte claude: 1. mesaja hemen, 2. mesaja 1 sn sonra "result" yazar.
        let script = #"read a; echo '{"type":"result","is_error":false,"result":"one"}'; read b; sleep 1; echo '{"type":"result","is_error":false,"result":"two"}'; sleep 5"#
        let session = try CLISession(executable: "/bin/sh", arguments: ["-c", script],
                                     workingDirectory: FileManager.default.temporaryDirectory)
        defer { session.terminate() }
        let first = try await session.send("1", timeout: .milliseconds(400))
        XCTAssertEqual(first.text, "one")
        // 1. isteğin 400 ms'lik sayacı, 2. istek beklerken dolar. Eskiden 2. isteği "timeout" ile bitiriyordu.
        let second = try await session.send("2", timeout: .seconds(4))
        XCTAssertEqual(second.text, "two")
    }
}
