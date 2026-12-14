@preconcurrency import AVFoundation
import Speech
import XCTest
@testable import Glossmark

/// Yeni cihaz üstü tanıma: `say` ile üretilen soruyu dosyadan besler.
@available(macOS 26.0, *)
@MainActor
final class AnalyzerSessionTests: XCTestCase {
    static let questions = [
        "What is that downfall?",
        "Who is Nate Silver?",
        "What does the Global Poker Index mean?",
        "Where is Las Vegas located?",
    ]

    func testTranscribesSpokenQuestions() async throws {
        await AnalyzerSession.prepare()
        guard let target = AnalyzerSession.format else { throw XCTSkip("konuşma modeli yüklü değil") }
        for q in Self.questions {
            let url = try Self.speak(q)
            let file = try AVAudioFile(forReading: url)
            let session = AnalyzerSession(contextualStrings: ["Nate Silver", "Global Poker Index", "Las Vegas"])
            let sink = AnalyzerSession.makeSink(session.continuation, from: file.processingFormat, to: target)
            while file.framePosition < file.length {
                let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
                try file.read(into: buf)
                sink(buf)
            }
            let text = await session.finish()
            print("ANALYZER \"\(q)\" -> \"\(text)\"")
            XCTAssertEqual(Self.words(text), Self.words(q), q)
        }
    }

    static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func speak(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".aiff")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-o", url.path, text]
        try p.run()
        p.waitUntilExit()
        return url
    }
}
