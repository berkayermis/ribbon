import Speech
import XCTest
@testable import Glossmark

/// M2 ölçütü: "What is DraftKings?" doğru yazıya dökülür (contextualStrings ile).
/// Ses `say` ile üretilir; mikrofon gerekmez. Konuşma tanıma izni yoksa atlanır.
final class SpeechRecognitionTests: XCTestCase {

    func transcribe(_ sentence: String, context: [String]) throws -> String {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw XCTSkip("Glossmark'a konuşma tanıma izni verilmemiş")
        }
        let recognizer = try XCTUnwrap(SFSpeechRecognizer(locale: Locale(identifier: "en-US")))
        try XCTSkipUnless(recognizer.supportsOnDeviceRecognition, "cihaz üstü tanıma yok")

        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("glossmark-q-\(UUID()).aiff")
        defer { try? FileManager.default.removeItem(at: audio) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", audio.path, sentence]
        try say.run()
        say.waitUntilExit()

        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.taskHint = .search
        request.contextualStrings = context

        let done = expectation(description: "final")
        nonisolated(unsafe) var text = ""
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result, result.isFinal { text = result.bestTranscription.formattedString; done.fulfill() }
            else if error != nil { done.fulfill() }
        }
        wait(for: [done], timeout: 20)
        task.cancel()
        return text
    }

    func testWhatIsDraftKings() throws {
        let context = ContextualStrings.from(page: OCRServiceTests.page)
        let text = try transcribe("What is DraftKings?", context: context)
        print("transcript:", text)
        XCTAssertTrue(text.contains("DraftKings"), "transkript: \(text)")
    }

    func testWhereIsLasVegas() throws {
        let context = ContextualStrings.from(page: OCRServiceTests.page)
        let text = try transcribe("Where is Las Vegas located?", context: context)
        print("transcript:", text)
        XCTAssertTrue(text.contains("Las Vegas"), "transkript: \(text)")
    }
}
