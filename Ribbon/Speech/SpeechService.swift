import AVFoundation
import Observation
import Speech
import os

private let log = Logger(subsystem: "com.berkayermis.ribbon", category: "SpeechService")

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
    private(set) var transcript = "" {
        didSet { if transcript != oldValue, isActive { onTranscript?(transcript) } }
    }
    @ObservationIgnored var onTranscript: ((String) -> Void)?
    /// 0–1 arası ses şiddeti (çentikteki küçük dalga için).
    private(set) var level: Float = 0

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var finalWaiter: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var gotFinal = false
    /// macOS 26'da `AnalyzerSession` (tür silinmiş; eski sürümlerde derlensin diye).
    @ObservationIgnored private var modern: AnyObject?
    /// Hangi tanıyıcı kullanılıyor (log ve test için).
    private(set) var engineName = "SFSpeechRecognizer"

    var isActive: Bool { state == .listening || state == .finishing }

    func start(contextualStrings: [String]) {
        guard !isActive else { return }
        transcript = ""
        gotFinal = false

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        let onLevel = Self.makeLevelHandler { [weak self] l in
            guard let self, self.state == .listening else { return }
            self.level = self.level * 0.6 + l * 0.4
        }

        if #available(macOS 26.0, *), let target = AnalyzerSession.format {
            let session = AnalyzerSession(contextualStrings: contextualStrings)
            session.onText = { [weak self] text in
                guard let self, self.isActive else { return }
                self.transcript = text
            }
            modern = session
            engineName = "SpeechAnalyzer"
            // Bu geri çağrı ses iş parçacığında çalışır; nonisolated yardımcıyla kurulur (Swift 6).
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                             block: Self.makeTapBlock(AnalyzerSession.makeSink(session.continuation, from: format, to: target),
                                                      onLevel: onLevel))
            startEngine()
            return
        }
        engineName = "SFSpeechRecognizer"

        guard let recognizer, recognizer.isAvailable else {
            state = .error(L("Speech recognition is not available right now"))
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            // Ses cihaz dışına çıkmasın: sunucu tanımasına düşme.
            state = .error(L("On-device English recognition is missing. Download it in System Settings > Keyboard > Dictation."))
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .search
        request.contextualStrings = Array(contextualStrings.prefix(100))
        self.request = request

        // Bu iki geri çağrı arka plan iş parçacıklarında çalışır. MainActor metodunun içinde
        // yazılırsa Swift 6 onları MainActor'a ait sayar ve çalışma anında uygulamayı durdurur.
        // Bu yüzden nonisolated yardımcılarla kurulurlar.
        nonisolated(unsafe) let sfRequest = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.makeTapBlock({ sfRequest.append($0) }, onLevel: onLevel))
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal, failed in
            self?.handle(text: text, isFinal: isFinal, failed: failed)
        })

        startEngine()
    }

    private func startEngine() {
        do {
            engine.prepare()
            try engine.start()
            state = .listening
            log.info("listening with \(self.engineName, privacy: .public)")
        } catch {
            log.error("audio engine failed: \(error.localizedDescription, privacy: .public)")
            teardown()
            state = .error(L("Couldn't open the microphone"))
        }
    }

    /// Tuş bırakıldı. Biraz daha dinler, sonra son transkripti döndürür.
    func stop() async -> String {
        guard state == .listening else { return transcript }
        state = .finishing
        try? await Task.sleep(for: Self.tailDuration)

        engine.stop()
        engine.inputNode.removeTap(onBus: 0)

        if #available(macOS 26.0, *), let session = modern as? AnalyzerSession {
            let text = await session.finish()
            modern = nil
            if !text.isEmpty { transcript = text }
            let result = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            teardown()
            state = .idle
            return result
        }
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
        _ sink: @escaping @Sendable (AVAudioPCMBuffer) -> Void, onLevel: @escaping @Sendable (Float) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            sink(buffer)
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
        if #available(macOS 26.0, *), let session = modern as? AnalyzerSession { session.cancel() }
        modern = nil
        request = nil
        resumeWaiter()
    }
}
