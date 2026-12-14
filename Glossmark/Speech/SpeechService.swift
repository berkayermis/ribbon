import AVFoundation
import Observation
import Speech
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "SpeechService")

/// Push-to-talk ses tanıma. Sadece cihaz üstünde çalışır; ses hiçbir yere gönderilmez.
@MainActor @Observable
final class SpeechService {
    enum State: Equatable {
        case idle
        case listening
        /// Tuş bırakıldı; son kelime kesilmesin diye biraz daha dinleniyor.
        case finishing
        case error(String)
    }

    /// keyUp'tan sonra dinlemeye devam süresi (PLAN §3).
    static let tailDuration: Duration = .milliseconds(300)
    /// Son sonucu bekleme sınırı.
    static let finalResultTimeout: Duration = .seconds(1)

    private(set) var state: State = .idle
    private(set) var transcript = ""
    /// 0–1 arası ses şiddeti (çentikteki küçük dalga için).
    private(set) var level: Float = 0

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var finalWaiter: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var gotFinal = false

    var isActive: Bool { state == .listening || state == .finishing }

    func start(contextualStrings: [String]) {
        guard !isActive else { return }
        transcript = ""
        gotFinal = false

        guard let recognizer, recognizer.isAvailable else {
            state = .error("Konuşma tanıma şu an kullanılamıyor")
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            // Ses cihaz dışına çıkmasın: sunucu tanımasına düşme.
            state = .error("Cihaz üstü İngilizce tanıma yok. Sistem Ayarları > Klavye > Dikte'den indir.")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .search
        request.contextualStrings = Array(contextualStrings.prefix(100))
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        // Bu iki geri çağrı arka plan iş parçacıklarında çalışır. MainActor metodunun içinde
        // yazılırsa Swift 6 onları MainActor'a ait sayar ve çalışma anında uygulamayı durdurur.
        // Bu yüzden nonisolated yardımcılarla kurulurlar.
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.makeTapBlock(request, onLevel: Self.makeLevelHandler { [weak self] l in
                             guard let self, self.state == .listening else { return }
                             self.level = self.level * 0.6 + l * 0.4
                         }))
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal, failed in
            self?.handle(text: text, isFinal: isFinal, failed: failed)
        })

        do {
            engine.prepare()
            try engine.start()
            state = .listening
        } catch {
            log.error("audio engine failed: \(error.localizedDescription, privacy: .public)")
            teardown()
            state = .error("Mikrofon açılamadı")
        }
    }

    /// Tuş bırakıldı. Biraz daha dinler, sonra son transkripti döndürür.
    func stop() async -> String {
        guard state == .listening else { return transcript }
        state = .finishing
        try? await Task.sleep(for: Self.tailDuration)

        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()

        if !gotFinal {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                finalWaiter = c
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: Self.finalResultTimeout)
                    self?.resumeWaiter()
                }
            }
        }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        teardown()
        state = .idle
        return text
    }

    func reset() {
        teardown()
        transcript = ""
        state = .idle
    }

    private nonisolated static func makeTapBlock(
        _ request: SFSpeechAudioBufferRecognitionRequest, onLevel: @escaping @Sendable (Float) -> Void
    ) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
            onLevel(Self.rmsLevel(buffer))
        }
    }

    private nonisolated static func makeLevelHandler(_ deliver: @escaping @MainActor (Float) -> Void) -> @Sendable (Float) -> Void {
        { level in Task { @MainActor in deliver(level) } }
    }

    /// RMS → 0–1 (yaklaşık -50…-10 dB aralığı).
    nonisolated static func rmsLevel(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        let db = 20 * log10(max(rms, 1e-6))
        return min(1, max(0, (db + 50) / 40))
    }

    private nonisolated static func makeResultHandler(
        _ deliver: @escaping @MainActor (String?, Bool, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in deliver(text, isFinal, failed) }
        }
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool) {
        guard isActive else { return }
        if let text { transcript = text }
        if isFinal || failed {
            gotFinal = true
            resumeWaiter()
        }
    }

    private func resumeWaiter() {
        finalWaiter?.resume()
        finalWaiter = nil
    }

    private func teardown() {
        level = 0
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        task = nil
        request = nil
        resumeWaiter()
    }
}
