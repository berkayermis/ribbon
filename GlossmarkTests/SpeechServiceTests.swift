import AVFoundation
import XCTest
@testable import Glossmark

/// Çökme regresyonu: ses geri çağrısı arka plan iş parçacığında çalışınca uygulama durmamalı.
@MainActor
final class SpeechServiceTests: XCTestCase {
    func testStartAndStopWithMicrophone() async throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw XCTSkip("mikrofon izni yok")
        }
        let speech = SpeechService()
        speech.start(contextualStrings: ["DraftKings"])
        guard speech.state == .listening else { throw XCTSkip("dinleme başlamadı: \(speech.state)") }
        // Ses tap'i ve tanıma geri çağrıları arka planda birkaç kez çalışsın.
        try await Task.sleep(for: .seconds(1.5))
        _ = await speech.stop()
        XCTAssertEqual(speech.state, .idle)
    }
}
