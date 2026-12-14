import XCTest
@testable import Glossmark

/// PLAN §10 kabul testleri (alt çizgi kısmı), fixtures/on-the-edge-p2.png üzerinde.
final class LocalMatcherTests: XCTestCase {
    let page = OCRServiceTests.page

    func matched(_ question: String) -> LocalMatcher.Match? {
        LocalMatcher.match(question: question, in: page)
    }

    func line(of match: LocalMatcher.Match) -> Int { page.words[match.wordIndices[0]].lineIndex }

    func testLasVegasInSecondParagraph() throws {
        let m = try XCTUnwrap(matched("Where is Las Vegas located?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "las vegas")
        XCTAssertTrue(page.lines[line(of: m)].text.contains("joke among my friends"))
    }

    func testDraftKings() throws {
        let m = try XCTUnwrap(matched("What is DraftKings?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "draftkings")
    }

    func testNashExtendsToNashEquilibria() throws {
        let m = try XCTUnwrap(matched("Who is Nash?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "nash equilibria")
    }

    func testGlobalPokerIndex() throws {
        let m = try XCTUnwrap(matched("What is the Global Poker Index?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "global poker index")
    }

    func testTheRiverFirstOccurrence() throws {
        let m = try XCTUnwrap(matched("What does the River mean?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "the river")
        let firstRiverLine = page.lines.first { $0.role == .body && $0.text.contains("the River") }!.index
        XCTAssertEqual(line(of: m), firstRiverLine)
    }

    func testOxfordPhilosophersSpansTwoLines() throws {
        let m = try XCTUnwrap(matched("Who are Oxford philosophers?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "oxford philosophers")
        XCTAssertEqual(LocalMatcher.lineRects(for: m, in: page).count, 2, "iki satıra bölünen alt çizgi")
    }

    func testAlexKarpNotOnPage() {
        XCTAssertNil(matched("Who is Alex Karp?"))
    }

    func testFuzzyTranscription() throws {
        // Konuşma tanıma küçük hata yapabilir.
        let m = try XCTUnwrap(matched("What is Draft Kings?") ?? matched("What is draftkins?"))
        XCTAssertEqual(TextNormalizer.normalize(m.text), "draftkings")
    }

    func testHyphenJoinedAcrossLines() {
        let w = { (t: String, x: CGFloat, y: CGFloat) in (text: t, box: CGRect(x: x, y: y, width: 0.05, height: 0.02)) }
        let l1 = RawLine(words: [w("major", 0.1, 0.3), w("U.S.", 0.2, 0.3), w("sports-", 0.3, 0.3)],
                         box: CGRect(x: 0.1, y: 0.3, width: 0.25, height: 0.02))
        let l2 = RawLine(words: [w("books", 0.1, 0.34), w("banned", 0.2, 0.34)],
                         box: CGRect(x: 0.1, y: 0.34, width: 0.15, height: 0.02))
        let p = PageModel.build(rawLines: [l1, l2], imageSize: CGSize(width: 100, height: 100))
        let m = LocalMatcher.match(phrase: "sportsbooks", in: p)
        XCTAssertEqual(m?.wordIndices.count, 2)
        XCTAssertEqual(m.map { LocalMatcher.lineRects(for: $0, in: p).count }, 2)
    }

    /// M3 ölçütü: yerel eşleştirme 300 ms'nin çok altında.
    func testSpeed() {
        let questions = ["Where is Las Vegas located?", "What is DraftKings?", "Who is Nash?",
                         "What is the Global Poker Index?", "What does the River mean?",
                         "Who are Oxford philosophers?", "Who is Alex Karp?"]
        let start = Date()
        for q in questions { _ = matched(q) }
        let perQuestion = Date().timeIntervalSince(start) / Double(questions.count)
        XCTAssertLessThan(perQuestion, 0.05, "soru başına \(perQuestion * 1000) ms")
    }

    func testLevenshtein() {
        XCTAssertEqual(LocalMatcher.levenshtein("vegas", "vegas", limit: 1), 0)
        XCTAssertEqual(LocalMatcher.levenshtein("vegas", "vagas", limit: 1), 1)
        XCTAssertGreaterThan(LocalMatcher.levenshtein("karp", "also", limit: 1), 1)
    }
}

/// Plan sorularının alt çizgilerini fixture'a çizer (GLOSSMARK_DEBUG_PNG verilirse).
final class UnderlineRenderTests: XCTestCase {
    func testRenderUnderlines() throws {
        guard let out = ProcessInfo.processInfo.environment["GLOSSMARK_DEBUG_PNG"] else {
            throw XCTSkip("GLOSSMARK_DEBUG_PNG verilmedi")
        }
        let img = try OCRServiceTests.fixtureImage()
        let page = OCRServiceTests.page
        let W = CGFloat(img.width), H = CGFloat(img.height)
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(CGColor(red: 1, green: 0.6, blue: 0.04, alpha: 1))
        for q in ["Where is Las Vegas located?", "What is DraftKings?", "Who is Nash?", "What is the Global Poker Index?",
                  "What does the River mean?", "Who are Oxford philosophers?", "Who is Alex Karp?"] {
            guard let m = LocalMatcher.match(question: q, in: page) else { continue }
            for r in LocalMatcher.lineRects(for: m, in: page) {
                ctx.fill(CGRect(x: r.minX * W, y: (1 - r.maxY) * H - 4, width: r.width * W, height: 3))
            }
        }
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }
}
